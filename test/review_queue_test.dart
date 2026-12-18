import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/review_queue.dart';

Set<String> kinds(Person p, List<Person> batch, {String raw = ''}) =>
    ReviewQueue.flagsFor(p, batch, rawText: raw).map((f) => f.kind).toSet();

void main() {
  test('OCR 원래 판독은 한 번만 기록하고 직접 추가한 인물에는 만들지 않는다', () {
    final parsed = Person(id: 'p1', nameHanja: '聖申', rawText: '子聖申');
    ReviewQueue.recordOcrReading(parsed);
    parsed.nameHanja = '聖甲';
    ReviewQueue.recordOcrReading(parsed);
    expect(parsed.ocrNameHanja, '聖申');
    expect(parsed.nameEditedFromOcr, isTrue);
    final manual = Person(id: 'manual_1', nameHanja: '格');
    ReviewQueue.recordOcrReading(manual);
    expect(manual.ocrNameHanja, isNull);
  });

  test('이름 없는 딸은 이름을 만들지 않고 근거 확인 대상으로 둔다', () {
    final daughter = Person(id: 'd', gender: 'F', sega: 22, rawText: '女適權龜壽');
    final flags = kinds(daughter, [daughter]);
    expect(flags, contains('unnamed_female'));
    expect(flags, isNot(contains('missing_name')));
    expect(daughter.nameHanja, isEmpty);
  });

  test('다른 판독 경로에 같은 이름이 없을 때만 불일치로 표시한다', () {
    const raw = '子格 壬辰生\n\n[OCR 비교 결과 · 전체/세로 열]\n子 格 壬辰生\n子核';
    final found = Person(id: 'a', nameHanja: '格', sega: 21, rawText: '子格');
    final absent = Person(id: 'b', nameHanja: '昃', sega: 21, rawText: '子昃');
    expect(kinds(found, [found, absent], raw: raw), isNot(contains('path_disagreement')));
    expect(kinds(absent, [found, absent], raw: raw), contains('path_disagreement'));
    // 비교 판독이 없으면 불일치를 만들지 않는다.
    expect(kinds(absent, [absent], raw: '子昃'), isNot(contains('path_disagreement')));
  });

  test('양자·출계와 페이지 이어짐 표기는 관계를 정하지 않고 검토로만 보낸다', () {
    final adopted = Person(id: 'a', nameHanja: '承勳', sega: 23,
        rawText: '子承勳 出系顯龍后');
    final cont = Person(id: 'c', nameHanja: '炳吉', sega: 25, rawText: '子炳吉 見下');
    expect(kinds(adopted, [adopted]), contains('adoption'));
    expect(adopted.fatherId, isNull);
    expect(kinds(cont, [cont]), contains('continuation'));
  });

  test('윗세대가 있는데 부모가 없으면 관계 확인 대상이다', () {
    final father = Person(id: 'f', nameHanja: '昃', sega: 20, rawText: '子昃');
    final son = Person(id: 's', nameHanja: '格', sega: 21, rawText: '子格');
    expect(kinds(son, [father, son]), contains('no_parent'));
    expect(kinds(father, [father, son]), isNot(contains('no_parent')));
    son.fatherId = 'f';
    expect(kinds(son, [father, son]), isNot(contains('no_parent')));
  });

  test('요약은 분자와 분모를 함께 보여 주고 검수 완료 인물은 확인 필요에서 뺀다', () {
    final a = Person(id: 'a', nameHanja: '格', sega: 21, rawText: '子格');
    final b = Person(id: 'b', nameHanja: '', rawText: '子');
    final c = Person(id: 'c', nameHanja: '核', rawText: '子核');
    ReviewQueue.mark(c, Person.reviewReviewed, at: DateTime.utc(2026));
    ReviewQueue.mark(b, Person.reviewUncertain, at: DateTime.utc(2026));
    final summary = ReviewQueue.summarize([a, b, c]);
    expect(summary.label, '검수 완료 1/3명 · 불명확 1/3명 · 확인 필요 1/3명');
    expect(ReviewQueue.attentionFirst([a, b, c]).map((p) => p.id), ['b', 'a', 'c']);
    ReviewQueue.mark(c, Person.reviewUnreviewed);
    expect(c.reviewedAt, isNull);
    expect(() => ReviewQueue.mark(c, 'done'), throwsArgumentError);
  });

  test('저장 형식은 알 수 없는 검수 상태를 검수 전으로 읽는다', () {
    final map = Person(id: 'x', reviewStatus: Person.reviewReviewed).toMap()
      ..['review_status'] = 'bogus';
    expect(Person.fromMap(map).reviewStatus, Person.reviewUnreviewed);
  });

  test('있을 수 없는 간지(甲丑)는 판독 확인 대상으로 표시하고 올바른 간지는 표시하지 않는다', () {
    final bad = Person(id: 'g1', nameHanja: '格', gender: 'M', rawText: '子格 甲丑生')
      ..birthDateLunar = '甲丑生';
    final good = Person(id: 'g2', nameHanja: '格', gender: 'M', rawText: '子格 甲子生')
      ..birthDateLunar = '甲子生';
    expect(ReviewQueue.flagsFor(bad, [bad]).map((f) => f.kind), contains('invalid_ganzhi'));
    expect(ReviewQueue.flagsFor(good, [good]).map((f) => f.kind), isNot(contains('invalid_ganzhi')));
  });
}
