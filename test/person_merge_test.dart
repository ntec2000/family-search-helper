import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/person_merge.dart';

void main() {
  group('중복 합치기 (사람 확인 후 실행)', () {
    test('빈 항목은 다른 쪽 값으로 채우고 원문은 둘 다 보존한다', () {
      final keep = Person(
        id: 'a',
        nameHanja: '賢東',
        nameHangul: '현동',
        sega: 24,
        rawText: '子賢東 二十四世',
      );
      final remove = Person(
        id: 'b',
        nameHanja: '賢東',
        nameHangul: '현동',
        sega: 24,
        birthDateLunar: '丁亥年 生',
        spouseHanja: '盧氏',
        rawText: '子賢東 配交河盧氏 丁亥生',
      );
      final r = mergePersons(keep: keep, remove: remove, all: [keep, remove]);
      expect(r.merged.id, 'a');
      expect(r.merged.birthDateLunar, '丁亥年 生');
      expect(r.merged.spouseHanja, '盧氏');
      expect(r.merged.rawText, contains('子賢東 二十四世'));
      expect(r.merged.rawText, contains('配交河盧氏'));
      expect(r.conflicts, isEmpty);
      // 입력은 바뀌지 않는다.
      expect(keep.birthDateLunar, isNull);
    });

    test('값이 다르면 추측하지 않고 충돌로 남긴다', () {
      final keep = Person(
          id: 'a', nameHanja: '賢東', nameHangul: '현동', sega: 24,
          birthDateLunar: '丁亥年 生');
      final remove = Person(
          id: 'b', nameHanja: '賢東', nameHangul: '현동', sega: 25,
          birthDateLunar: '戊子年 生');
      final r = mergePersons(keep: keep, remove: remove, all: [keep, remove]);
      expect(r.merged.sega, 24);
      expect(r.merged.birthDateLunar, '丁亥年 生');
      expect(r.conflicts.length, 2);
      expect(r.merged.reviewFlags, contains('중복 합치기 충돌 확인 필요'));
      expect(r.merged.note, contains('戊子年'));
    });

    test('다른 인물의 관계는 남길 기록으로 옮겨진다', () {
      final keep = Person(id: 'a', nameHanja: '賢東', nameHangul: '현동');
      final remove = Person(id: 'b', nameHanja: '賢東', nameHangul: '현동');
      final child = Person(
          id: 'c', nameHanja: '炳吉', nameHangul: '병길', fatherId: 'b');
      final father = Person(
          id: 'd', nameHanja: '核', nameHangul: '핵', childrenIds: ['b', 'a']);
      final r = mergePersons(
          keep: keep, remove: remove, all: [keep, remove, child, father]);
      final updatedChild =
          r.updatedOthers.firstWhere((p) => p.id == 'c');
      final updatedFather =
          r.updatedOthers.firstWhere((p) => p.id == 'd');
      expect(updatedChild.fatherId, 'a');
      expect(updatedFather.childrenIds, ['a']);
      // 원본 목록은 바뀌지 않는다.
      expect(child.fatherId, 'b');
    });

    test('자녀 목록은 합치고 자기 참조는 만들지 않는다', () {
      final keep = Person(
          id: 'a', nameHanja: '賢東', childrenIds: ['c', 'b']);
      final remove = Person(
          id: 'b', nameHanja: '賢東', childrenIds: ['c', 'd', 'a']);
      final r = mergePersons(keep: keep, remove: remove, all: [keep, remove]);
      expect(r.merged.childrenIds, ['c', 'd']);
    });
  });
}
