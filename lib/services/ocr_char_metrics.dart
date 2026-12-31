import 'dart:typed_data';

/// 사람이 확인한 정답 전사와 OCR 결과의 문자 단위 비교.
/// 결과는 항상 분자·분모(정답 문자 수)를 함께 보존한다. 정답이 없는
/// 자료에서는 계산하지 않으며, 합성 문자열 결과를 실제 족보 성능으로 쓰지 않는다.
class CharErrorCounts {
  final int referenceChars;
  final int substitutions;
  final int deletions;
  final int insertions;
  const CharErrorCounts({
    required this.referenceChars,
    required this.substitutions,
    required this.deletions,
    required this.insertions,
  });

  int get errors => substitutions + deletions + insertions;
  int get correct => referenceChars - substitutions - deletions;

  /// CER = (S + D + I) / N. 정답 문자가 0이면 정의하지 않는다(null).
  double? get cer => referenceChars == 0 ? null : errors / referenceChars;

  CharErrorCounts operator +(CharErrorCounts other) => CharErrorCounts(
    referenceChars: referenceChars + other.referenceChars,
    substitutions: substitutions + other.substitutions,
    deletions: deletions + other.deletions,
    insertions: insertions + other.insertions,
  );

  Map<String, Object?> toJson() => {
    'referenceChars': referenceChars,
    'substitutions': substitutions,
    'deletions': deletions,
    'insertions': insertions,
    'errors': errors,
    'cer': cer == null ? null : '$errors/$referenceChars',
    'correctChars': '$correct/$referenceChars',
  };
}

class OcrCharMetrics {
  static final _space = RegExp(r'\s+');
  static final _han = RegExp(r'[㐀-䶿一-鿿豈-﫿\u{20000}-\u{3134f}]', unicode: true);

  /// 공백은 비교에서 제외한다. [hanOnly]면 한자(확장·호환 포함)만 남긴다.
  /// 이체자·호환 한자를 다른 글자로 바꾸지 않는다.
  static List<String> normalize(String text, {bool hanOnly = false}) {
    final runes = text.replaceAll(_space, '').runes.map(String.fromCharCode);
    return hanOnly ? runes.where(_han.hasMatch).toList() : runes.toList();
  }

  static CharErrorCounts compare(
    String reference,
    String hypothesis, {
    bool hanOnly = false,
  }) {
    final ref = normalize(reference, hanOnly: hanOnly);
    final hyp = normalize(hypothesis, hanOnly: hanOnly);
    final n = ref.length, m = hyp.length;
    // (cost, sub, del, ins) 동적 계획. 동률이면 치환 → 삭제 → 삽입 순.
    var prev = List.generate(m + 1, (j) => (j, 0, 0, j));
    for (var i = 1; i <= n; i++) {
      final cur = List.filled(m + 1, (0, 0, 0, 0));
      cur[0] = (i, 0, i, 0);
      for (var j = 1; j <= m; j++) {
        final same = ref[i - 1] == hyp[j - 1];
        final d = prev[j - 1];
        var best = (d.$1 + (same ? 0 : 1), d.$2 + (same ? 0 : 1), d.$3, d.$4);
        final up = prev[j];
        if (up.$1 + 1 < best.$1) best = (up.$1 + 1, up.$2, up.$3 + 1, up.$4);
        final left = cur[j - 1];
        if (left.$1 + 1 < best.$1) {
          best = (left.$1 + 1, left.$2, left.$3, left.$4 + 1);
        }
        cur[j] = best;
      }
      prev = cur;
    }
    final r = prev[m];
    return CharErrorCounts(
      referenceChars: n,
      substitutions: r.$2,
      deletions: r.$3,
      insertions: r.$4,
    );
  }

  /// Return substitution pairs from the same deterministic edit alignment as
  /// [compare]. Keys are records, so arbitrary Unicode cannot collide.
  static Map<(String, String), int> substitutionPairs(
    String reference,
    String hypothesis, {
    bool hanOnly = false,
  }) {
    final ref = normalize(reference, hanOnly: hanOnly);
    final hyp = normalize(hypothesis, hanOnly: hanOnly);
    final n = ref.length, m = hyp.length;
    // One byte per cell: 0 diagonal, 1 deletion, 2 insertion. Refuse an
    // unbounded allocation; callers should split large pages into regions.
    if ((n + 1) * (m + 1) > 16000000) {
      throw const FormatException('텍스트가 너무 깁니다. 비교 항목을 구획별로 나누세요.');
    }
    final directions = Uint8List((n + 1) * (m + 1));
    for (var j = 1; j <= m; j++) {
      directions[j] = 2;
    }
    var prev = List<int>.generate(m + 1, (j) => j);
    for (var i = 1; i <= n; i++) {
      final cur = List<int>.filled(m + 1, 0);
      cur[0] = i;
      directions[i * (m + 1)] = 1;
      for (var j = 1; j <= m; j++) {
        var cost = prev[j - 1] + (ref[i - 1] == hyp[j - 1] ? 0 : 1);
        var direction = 0;
        if (prev[j] + 1 < cost) {
          cost = prev[j] + 1;
          direction = 1;
        }
        if (cur[j - 1] + 1 < cost) {
          cost = cur[j - 1] + 1;
          direction = 2;
        }
        cur[j] = cost;
        directions[i * (m + 1) + j] = direction;
      }
      prev = cur;
    }
    final pairs = <(String, String), int>{};
    var i = n, j = m;
    while (i > 0 || j > 0) {
      final direction = directions[i * (m + 1) + j];
      if (direction == 0) {
        final pair = (ref[i - 1], hyp[j - 1]);
        if (pair.$1 != pair.$2) {
          pairs.update(pair, (v) => v + 1, ifAbsent: () => 1);
        }
        i--;
        j--;
      } else if (direction == 1) {
        i--;
      } else {
        j--;
      }
    }
    return pairs;
  }

  /// 이름 단위 비교: 정답 이름 중 결과 목록에 정확히 같은 이름이 있는 수.
  /// 같은 이름을 두 번 세지 않도록 결과 쪽 일치 항목을 소모한다.
  static ({int matched, int reference, int extra, List<String> missing})
  compareNames(List<String> reference, List<String> recognized) {
    final pool = [...recognized.map((n) => n.replaceAll(_space, ''))];
    final missing = <String>[];
    var matched = 0;
    for (final name in reference.map((n) => n.replaceAll(_space, ''))) {
      final index = pool.indexOf(name);
      if (index >= 0) {
        matched++;
        pool.removeAt(index);
      } else {
        missing.add(name);
      }
    }
    return (
      matched: matched,
      reference: reference.length,
      extra: pool.length,
      missing: missing,
    );
  }
}
