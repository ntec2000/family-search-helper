/// 족보 번역 규칙(v3.2) — 순수 Dart 규칙 모음.
///
/// 원칙(Peter 확정):
///  - 원문 한자를 보존하고 해석은 옆에 붙인다.
///  - 확실하지 않으면 해석을 비워 두고 "확인 필요"로 표시한다. 추측하지 않는다.
///  - 입양·출계·무후 등은 메모로만 기록하고 관계를 자동으로 잇지 않는다.
///
/// 이 파일은 플러터에 의존하지 않아 단위 테스트로 검증할 수 있다.
class JokboRules {
  JokboRules._();

  static const gan = '甲乙丙丁戊己庚辛壬癸';
  static const ji = '子丑寅卯辰巳午未申酉戌亥';

  /// 60갑자로 실제 존재하는 조합인지. 천간·지지 패리티가 맞아야 한다.
  /// 예) 甲子·乙丑 가능, 甲丑·乙子 불가능(OCR 오인식 의심).
  static bool isValidGanzhi(String gz) {
    if (gz.length != 2) return false;
    final g = gan.indexOf(gz[0]);
    final j = ji.indexOf(gz[1]);
    if (g < 0 || j < 0) return false;
    return g % 2 == j % 2;
  }

  // ── 한자 숫자 ──────────────────────────────────────────────
  static const _digit = <String, int>{
    '零': 0, '○': 0, '〇': 0,
    '一': 1, '二': 2, '三': 3, '四': 4, '五': 5,
    '六': 6, '七': 7, '八': 8, '九': 9,
  };

  /// 한자 숫자 표기 → 정수. 初七=7, 廿=20, 念=20, 卅=30, 二十一=21, 十=10.
  /// 해석할 수 없으면 null(추측하지 않음).
  static int? hanjaNumber(String s) {
    var t = s.trim();
    if (t.isEmpty) return null;
    final arabic = int.tryParse(t);
    if (arabic != null) return arabic;
    // 初는 날짜에서만 1~9 앞 접두(初七日). 단독 初는 1로 본다.
    if (t.startsWith('初')) {
      if (t.length == 1) return 1;
      final rest = hanjaNumber(t.substring(1));
      return (rest != null && rest >= 1 && rest <= 9) ? rest : null;
    }
    if (t == '廿' || t == '念') return 20;
    if (t == '卅') return 30;
    if (t.startsWith('廿') || t.startsWith('念')) {
      final rest = _digit[t.substring(1)];
      return (t.length == 2 && rest != null && rest > 0) ? 20 + rest : null;
    }
    if (t.startsWith('卅')) {
      final rest = _digit[t.substring(1)];
      return (t.length == 2 && rest != null && rest > 0) ? 30 + rest : null;
    }
    if (t.contains('百')) {
      final parts = t.split('百');
      if (parts.length != 2) return null;
      final hundreds = parts[0].isEmpty ? 1 : _digit[parts[0]];
      if (hundreds == null || hundreds == 0) return null;
      if (parts[1].isEmpty) return hundreds * 100;
      final rest = hanjaNumber(parts[1]);
      return rest == null ? null : hundreds * 100 + rest;
    }
    if (t.contains('十')) {
      final parts = t.split('十');
      if (parts.length != 2) return null;
      final tens = parts[0].isEmpty ? 1 : _digit[parts[0]];
      if (tens == null || tens == 0) return null;
      if (parts[1].isEmpty) return tens * 10;
      final ones = _digit[parts[1]];
      return (ones != null && parts[1].length == 1) ? tens * 10 + ones : null;
    }
    if (t.length == 1) return _digit[t];
    // 二一 같은 자리 나열은 연도 등에서만 쓰이므로 여기서는 해석하지 않는다.
    return null;
  }

  /// 전통 월 이름 → 월 번호. 正月=1, 冬月=11, 臘月=12.
  static const monthNames = <String, int>{
    '正': 1, '端': 5, '冬': 11, '臘': 12, '腊': 12,
  };

  /// 월 표기(한자 숫자 또는 전통 월 이름) → 1~12. 범위 밖이면 null.
  static int? monthNumber(String s) {
    final named = monthNames[s.trim()];
    if (named != null) return named;
    final n = hanjaNumber(s);
    return (n != null && n >= 1 && n <= 12) ? n : null;
  }

  /// 일 표기 → 1~30(음력). 범위 밖이면 null.
  static int? dayNumber(String s) {
    final n = hanjaNumber(s);
    return (n != null && n >= 1 && n <= 30) ? n : null;
  }

  // ── 좌향(坐向) ─────────────────────────────────────────────
  /// 24방위 순서(북쪽 子부터 시계 방향 15°씩).
  static const directions24 = <String>[
    '子', '癸', '丑', '艮', '寅', '甲', '卯', '乙',
    '辰', '巽', '巳', '丙', '午', '丁', '未', '坤',
    '申', '庚', '酉', '辛', '戌', '乾', '亥', '壬',
  ];

  static const _directionKo = <String, String>{
    '子': '북', '癸': '북북동', '丑': '북동', '艮': '동북',
    '寅': '동북동', '甲': '동동북', '卯': '동', '乙': '동동남',
    '辰': '동남동', '巽': '남동', '巳': '남동남', '丙': '남남동',
    '午': '남', '丁': '남남서', '未': '남서', '坤': '서남',
    '申': '남서서', '庚': '서남서', '酉': '서', '辛': '서북서',
    '戌': '북서서', '乾': '북서', '亥': '북서북', '壬': '북북서',
  };

  /// 가장 가까운 8방위 이름.
  static String _eightDirection(int index24) {
    const eight = ['북', '북동', '동', '남동', '남', '남서', '서', '북서'];
    return eight[((index24 + 1) ~/ 3) % 8];
  }

  /// "○坐○向" 해석. 앉은 방향(坐)과 향한 방향(向)이 정반대가 아니면
  /// 해석하지 않고 null을 돌려준다(원문은 호출부가 보존하고 확인 필요 표시).
  static String? orientationLabel(String sit, String face) {
    final si = directions24.indexOf(sit);
    final fi = directions24.indexOf(face);
    if (si < 0 || fi < 0) return null;
    if ((fi - si) % 24 != 12) return null; // 정반대가 아님 → 추측 금지
    final sitKo = _directionKo[sit] ?? sit;
    final faceKo = _directionKo[face] ?? face;
    return '$sit坐$face向 ($sitKo쪽에 앉아 $faceKo쪽을 향함, '
        '8방위로는 ${_eightDirection(si)}좌 ${_eightDirection(fi)}향)';
  }

  // ── 세로쓰기 읽기 순서 ─────────────────────────────────────
  /// OCR 요소(글자/단어 상자)를 족보 읽기 순서로 정렬한다.
  /// 세로쓰기: 가장 오른쪽 열부터, 열 안에서는 위→아래.
  /// 열은 x 중심이 가까운 요소끼리 묶는다(열 너비의 절반 이내).
  static List<T> sortVertical<T>(
    List<T> items, {
    required double Function(T) left,
    required double Function(T) top,
    required double Function(T) width,
    required double Function(T) height,
  }) {
    if (items.length < 2) return List.of(items);
    double centerX(T e) => left(e) + width(e) / 2;
    // 대표 글자 너비(중앙값)로 열 허용 오차를 정한다.
    final widths = items.map(width).where((w) => w > 0).toList()..sort();
    final medianW = widths.isEmpty ? 10.0 : widths[widths.length ~/ 2];
    final tolerance = medianW * 0.6;

    final columns = <List<T>>[];
    final columnCenters = <double>[];
    // 오른쪽 열부터 만들기 위해 x 중심 내림차순으로 넣는다.
    final byX = List.of(items)
      ..sort((a, b) => centerX(b).compareTo(centerX(a)));
    for (final e in byX) {
      final cx = centerX(e);
      var placed = false;
      for (var i = 0; i < columns.length; i++) {
        if ((columnCenters[i] - cx).abs() <= tolerance) {
          columns[i].add(e);
          // 열 중심을 평균으로 조금씩 맞춘다(기울어진 사진 보정).
          columnCenters[i] =
              (columnCenters[i] * (columns[i].length - 1) + cx) /
                  columns[i].length;
          placed = true;
          break;
        }
      }
      if (!placed) {
        columns.add([e]);
        columnCenters.add(cx);
      }
    }
    // 열 자체도 오른쪽→왼쪽 순서로.
    final order = List.generate(columns.length, (i) => i)
      ..sort((a, b) => columnCenters[b].compareTo(columnCenters[a]));
    final out = <T>[];
    for (final i in order) {
      final col = columns[i]
        ..sort((a, b) {
          final byTop = top(a).compareTo(top(b));
          if (byTop != 0) return byTop;
          return height(a).compareTo(height(b));
        });
      out.addAll(col);
    }
    return out;
  }
}

/// 인물별 "확인 필요" 사유. 확실하지 않은 해석을 비워 둔 이유를 남긴다.
class ReviewFlag {
  static const missingName = '이름 미확인';
  static const missingSega = '세(世) 미확인';
  static const impossibleGanzhi = '간지 조합 불가능(OCR 오인식 의심)';
  static const invalidDate = '날짜 범위 이상(확인 필요)';
  static const orientationMismatch = '좌향이 정반대가 아님(원문 확인)';
  static const adoption = '입양·출계 표기(관계는 사람이 확인)';
  static const noSuccessor = '무후 표기(자녀 없음으로 단정 금지)';
  static const ambiguousDaughter = '딸·사위 표기 모호(확인 필요)';
  static const ambiguous = '표기 모호(확인 필요)';
  static const hangulMismatch = '한글 병기와 한자음 불일치';
  static const continuation = '이어지는 기록 표기(다음 면 확인)';
}
