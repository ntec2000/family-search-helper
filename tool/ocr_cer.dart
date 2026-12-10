// 사람이 확인한 정답과 OCR 결과를 같은 기준으로 비교한다.
//
//   dart run tool/ocr_cer.dart pairs.json [--han-only]
//
// pairs.json 형식 (개인 자료이므로 저장소에 커밋하지 않는다):
// {"items": [{"id": "가문A-p12-구획1", "reference": "정답 전사", "hypothesis": "OCR 결과",
//             "referenceNames": ["..."], "recognizedNames": ["..."]}]}
// 개선 전후 비교는 같은 이미지·같은 정답으로 만든 두 파일을 각각 실행한다.
import 'dart:convert';
import 'dart:io';

import 'package:family_search_helper/services/ocr_char_metrics.dart';

void main(List<String> args) {
  final files = args.where((a) => !a.startsWith('--')).toList();
  if (files.length != 1) {
    stderr.writeln('사용법: dart run tool/ocr_cer.dart pairs.json [--han-only]');
    exit(64);
  }
  final hanOnly = args.contains('--han-only');
  final data = jsonDecode(File(files.single).readAsStringSync()) as Map<String, dynamic>;
  final items = (data['items'] as List).cast<Map<String, dynamic>>();
  var total = const CharErrorCounts(referenceChars: 0, substitutions: 0,
      deletions: 0, insertions: 0);
  var namesMatched = 0, namesReference = 0, namesExtra = 0;
  final rows = <Map<String, Object?>>[];
  for (final item in items) {
    final counts = OcrCharMetrics.compare(item['reference'] as String,
        item['hypothesis'] as String, hanOnly: hanOnly);
    total = total + counts;
    final row = <String, Object?>{'id': item['id'], ...counts.toJson()};
    if (item['referenceNames'] is List) {
      final names = OcrCharMetrics.compareNames(
          (item['referenceNames'] as List).cast<String>(),
          ((item['recognizedNames'] as List?) ?? const []).cast<String>());
      namesMatched += names.matched;
      namesReference += names.reference;
      namesExtra += names.extra;
      row['names'] = '${names.matched}/${names.reference}';
      row['missingNames'] = names.missing;
      row['extraNameCandidates'] = names.extra;
    }
    rows.add(row);
  }
  stdout.writeln(const JsonEncoder.withIndent('  ').convert({
    'mode': hanOnly ? 'han-only' : 'all-non-space-chars',
    'items': rows,
    'total': total.toJson(),
    if (namesReference > 0) 'names': '$namesMatched/$namesReference',
    if (namesReference > 0) 'extraNameCandidates': namesExtra,
    'note': '입력 자료 범위의 측정값입니다. 다른 가문·판본의 성능으로 일반화하지 마세요.',
  }));
}
