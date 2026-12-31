import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/ocr_char_metrics.dart';
import '../tool/ocr_cer.dart' as report;

void main() {
  test('치환·삭제·삽입을 분리하고 공백은 비교하지 않는다', () {
    final c = OcrCharMetrics.compare('子聖甲 壬辰生', '子聖申壬辰生生');
    expect(c.referenceChars, 6);
    expect(c.substitutions, 1);
    expect(c.deletions, 0);
    expect(c.insertions, 1);
    expect(c.toJson()['cer'], '2/6');
  });

  test('누락된 글자는 삭제로 센다', () {
    final c = OcrCharMetrics.compare('子炳吉', '子吉');
    expect((c.substitutions, c.deletions, c.insertions), (0, 1, 0));
  });

  test('한자만 비교하면 구두점과 한글은 제외하고 호환 한자는 바꾸지 않는다', () {
    final c = OcrCharMetrics.compare('子格, 이격', '子格', hanOnly: true);
    expect(c.errors, 0);
    expect(c.referenceChars, 2);
    expect(OcrCharMetrics.compare('豈', '豈', hanOnly: true).substitutions, 1);
  });

  test('정답이 비면 CER을 정의하지 않는다', () {
    expect(OcrCharMetrics.compare('', '子').cer, isNull);
  });

  test('이름 비교는 같은 결과 이름을 두 번 세지 않는다', () {
    final r = OcrCharMetrics.compareNames(['格', '格', '核'], ['格', '誤']);
    expect(r.matched, 1);
    expect(r.reference, 3);
    expect(r.extra, 1);
    expect(r.missing, ['格', '核']);
  });

  test('합계는 항목별 분자·분모를 더한다', () {
    final total =
        OcrCharMetrics.compare('子格', '子核') + OcrCharMetrics.compare('子昃', '子昃');
    expect(total.toJson()['cer'], '1/4');
  });

  test('치환 쌍은 확장 한자와 이체자를 구분한다', () {
    final pairs = OcrCharMetrics.substitutionPairs('𠀀甲甲 豈', '𠀁乙乙 豈');
    expect(pairs[('甲', '乙')], 2);
    expect(pairs[('𠀀', '𠀁')], 1);
    expect(pairs[('豈', '豈')], 1);
    expect(
      pairs.values.reduce((a, b) => a + b),
      OcrCharMetrics.compare('𠀀甲甲 豈', '𠀁乙乙 豈').substitutions,
    );
  });

  test('치환 쌍은 삽입·누락이 섞여도 기존 오류 집계와 일치한다', () {
    const values = ['', '甲', '乙', '甲乙', '乙甲', '甲甲乙', '甲乙甲'];
    for (final expected in values) {
      for (final actual in values) {
        final pairs = OcrCharMetrics.substitutionPairs(expected, actual);
        final total = pairs.values.fold<int>(0, (sum, count) => sum + count);
        expect(total, OcrCharMetrics.compare(expected, actual).substitutions,
            reason: '$expected / $actual');
      }
    }
  });

  test('가문별 합계와 전후 오류를 같은 정답에서 비교한다', () {
    final before = <Map<String, dynamic>>[
      {'id': 'a', 'group': 'g1', 'reference': '甲甲', 'hypothesis': '乙乙'},
      {'id': 'b', 'group': 'g2', 'reference': '丙丁', 'hypothesis': '丙丁'},
    ];
    final after = <Map<String, dynamic>>[
      {'id': 'b', 'group': 'g2', 'reference': '丙丁', 'hypothesis': '丙丁'},
      {'id': 'a', 'group': 'g1', 'reference': '甲甲', 'hypothesis': '甲乙'},
    ];
    final result = report.compareReports(before, after, false);
    final original = result['before'] as Map<String, Object?>;
    expect((original['groups'] as Map)['g1']['errors'], 2);
    expect((original['substitutions'] as List).first['count'], 2);
    expect((result['changes'] as List).first['deltaErrors'], -1);
  });

  test('정답과 가문이 다르거나 중복 id면 전후 비교를 거절한다', () {
    final base = <Map<String, dynamic>>[
      {'id': 'a', 'group': 'g', 'reference': '甲', 'hypothesis': '乙'},
    ];
    for (final bad in [
      <Map<String, dynamic>>[
        {'id': 'a', 'group': 'g', 'reference': '乙', 'hypothesis': '乙'},
      ],
      <Map<String, dynamic>>[
        {'id': 'a', 'group': 'h', 'reference': '甲', 'hypothesis': '乙'},
      ],
      <Map<String, dynamic>>[
        {
          'id': 'a',
          'group': 'g',
          'reference': '甲',
          'hypothesis': '乙',
          'referenceNames': ['甲'],
        },
      ],
      <Map<String, dynamic>>[base.first, base.first],
      <Map<String, dynamic>>[
        {'id': 'b', 'group': 'g', 'reference': '甲', 'hypothesis': '乙'},
      ],
    ]) {
      expect(
        () => report.compareReports(base, bad, false),
        throwsFormatException,
      );
    }
  });
}
