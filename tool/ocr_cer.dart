// 사람이 확인한 정답과 OCR 결과를 같은 기준으로 비교한다.
//
//   dart run tool/ocr_cer.dart pairs.json [--han-only]
//
// pairs.json 형식 (개인 자료이므로 저장소에 커밋하지 않는다):
// {"items": [{"id": "가문A-p12-구획1", "reference": "정답 전사", "hypothesis": "OCR 결과",
//             "referenceNames": ["..."], "recognizedNames": ["..."]}]}
// 개선 전후 비교는 같은 이미지·같은 정답으로 만든 두 파일을 함께 실행한다.
import 'dart:convert';
import 'dart:io';

import 'package:family_search_helper/services/ocr_char_metrics.dart';

void main(List<String> args) {
  final files = args.where((a) => !a.startsWith('--')).toList();
  if (files.isEmpty ||
      files.length > 2 ||
      args.any((a) => a.startsWith('--') && a != '--han-only')) {
    stderr.writeln(
      '사용법: dart run tool/ocr_cer.dart 이전.json [이후.json] [--han-only]',
    );
    exitCode = 64;
    return;
  }
  try {
    final hanOnly = args.contains('--han-only');
    final before = readItems(files.first);
    if (files.length == 1) {
      stdout.writeln(
        const JsonEncoder.withIndent('  ').convert(evaluate(before, hanOnly)),
      );
      return;
    }
    final after = readItems(files.last);
    stdout.writeln(
      const JsonEncoder.withIndent(
        '  ',
      ).convert(compareReports(before, after, hanOnly)),
    );
  } on FormatException catch (e) {
    stderr.writeln('비교 실패: ${e.message}');
    exitCode = 65;
  } on FileSystemException catch (_) {
    stderr.writeln('비교 파일을 읽을 수 없습니다.');
    exitCode = 66;
  } on TypeError catch (_) {
    stderr.writeln('비교 파일 형식이 올바르지 않습니다.');
    exitCode = 65;
  }
}

Map<String, Object?> compareReports(
  List<Map<String, dynamic>> before,
  List<Map<String, dynamic>> after,
  bool hanOnly,
) {
  final oldById = byId(before), newById = byId(after);
  if (oldById.length != newById.length ||
      !oldById.keys.every(newById.containsKey)) {
    throw const FormatException('전후 항목 id가 일치하지 않습니다.');
  }
  final changes = <Map<String, Object?>>[];
  for (final id in oldById.keys) {
    final a = oldById[id]!, b = newById[id]!;
    if (a['reference'] != b['reference'] ||
        a['group'] != b['group'] ||
        jsonEncode(a['referenceNames']) != jsonEncode(b['referenceNames'])) {
      throw const FormatException('전후 정답 또는 group이 일치하지 않습니다.');
    }
    final oldCounts = OcrCharMetrics.compare(
      a['reference'] as String,
      a['hypothesis'] as String,
      hanOnly: hanOnly,
    );
    final newCounts = OcrCharMetrics.compare(
      b['reference'] as String,
      b['hypothesis'] as String,
      hanOnly: hanOnly,
    );
    changes.add({
      'id': id,
      'beforeErrors': oldCounts.errors,
      'afterErrors': newCounts.errors,
      'deltaErrors': newCounts.errors - oldCounts.errors,
      'referenceChars': oldCounts.referenceChars,
    });
  }
  return {
    'before': evaluate(before, hanOnly),
    'after': evaluate(after, hanOnly),
    'changes': changes,
  };
}

List<Map<String, dynamic>> readItems(String path) {
  final data = jsonDecode(File(path).readAsStringSync());
  if (data is! Map || data['items'] is! List) {
    throw const FormatException('items 배열이 필요합니다.');
  }
  return (data['items'] as List).map((e) {
    if (e is! Map<String, dynamic> ||
        e['reference'] is! String ||
        e['hypothesis'] is! String ||
        (e.containsKey('group') && e['group'] is! String)) {
      throw const FormatException(
        '각 항목의 reference, hypothesis 및 선택 group을 확인하세요.',
      );
    }
    return e;
  }).toList();
}

Map<String, Map<String, dynamic>> byId(List<Map<String, dynamic>> items) {
  final result = <String, Map<String, dynamic>>{};
  for (final item in items) {
    final id = item['id'];
    if (id is! String || id.trim().isEmpty || result.containsKey(id)) {
      throw const FormatException('전후 비교에는 중복되지 않는 문자열 id가 필요합니다.');
    }
    result[id] = item;
  }
  return result;
}

Map<String, Object?> evaluate(List<Map<String, dynamic>> items, bool hanOnly) {
  var total = const CharErrorCounts(
    referenceChars: 0,
    substitutions: 0,
    deletions: 0,
    insertions: 0,
  );
  final groups = <String, CharErrorCounts>{};
  final pairs = <(String, String), int>{};
  var namesMatched = 0, namesReference = 0, namesExtra = 0;
  final rows = <Map<String, Object?>>[];
  for (final item in items) {
    final reference = item['reference'] as String,
        hypothesis = item['hypothesis'] as String;
    final counts = OcrCharMetrics.compare(
      reference,
      hypothesis,
      hanOnly: hanOnly,
    );
    total = total + counts;
    if (item['group'] is String) {
      final group = item['group'] as String;
      groups[group] =
          (groups[group] ??
              const CharErrorCounts(
                referenceChars: 0,
                substitutions: 0,
                deletions: 0,
                insertions: 0,
              )) +
          counts;
    }
    for (final e in OcrCharMetrics.substitutionPairs(
      reference,
      hypothesis,
      hanOnly: hanOnly,
    ).entries) {
      pairs.update(e.key, (v) => v + e.value, ifAbsent: () => e.value);
    }
    final row = <String, Object?>{'id': item['id'], ...counts.toJson()};
    if (item['referenceNames'] is List) {
      final names = OcrCharMetrics.compareNames(
        (item['referenceNames'] as List).cast<String>(),
        ((item['recognizedNames'] as List?) ?? const []).cast<String>(),
      );
      namesMatched += names.matched;
      namesReference += names.reference;
      namesExtra += names.extra;
      row['names'] = '${names.matched}/${names.reference}';
      row['missingNames'] = names.missing;
      row['extraNameCandidates'] = names.extra;
    }
    rows.add(row);
  }
  final sorted = pairs.entries.toList()
    ..sort((a, b) {
      final count = b.value.compareTo(a.value);
      if (count != 0) return count;
      final first = a.key.$1.compareTo(b.key.$1);
      return first != 0 ? first : a.key.$2.compareTo(b.key.$2);
    });
  return {
    'mode': hanOnly ? 'han-only' : 'all-non-space-chars',
    'items': rows,
    'total': total.toJson(),
    if (namesReference > 0) 'names': '$namesMatched/$namesReference',
    if (namesReference > 0) 'extraNameCandidates': namesExtra,
    'groups': {
      for (final entry in groups.entries) entry.key: entry.value.toJson(),
    },
    'substitutions': [
      for (final e in sorted)
        {'reference': e.key.$1, 'recognized': e.key.$2, 'count': e.value},
    ],
    'note': '입력 자료 범위의 측정값입니다. 다른 가문·판본의 성능으로 일반화하지 마세요.',
  };
}
