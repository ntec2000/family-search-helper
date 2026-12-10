import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/ocr_char_metrics.dart';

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
    final total = OcrCharMetrics.compare('子格', '子核') + OcrCharMetrics.compare('子昃', '子昃');
    expect(total.toJson()['cer'], '1/4');
  });
}
