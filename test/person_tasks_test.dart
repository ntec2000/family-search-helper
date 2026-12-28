import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/person_tasks.dart';

Person _p(
  String id, {
  String hanja = '',
  String hangul = '',
  int? sega,
  String? birthLunar,
  String? spouseHanja,
  String? fatherId,
  List<String>? reviewFlags,
  String? rawText,
}) =>
    Person(
      id: id,
      nameHanja: hanja,
      nameHangul: hangul,
      sega: sega,
      birthDateLunar: birthLunar,
      spouseHanja: spouseHanja,
      fatherId: fatherId,
      reviewFlags: reviewFlags,
      rawText: rawText,
    );

void main() {
  group('할 일 목록', () {
    test('확인 필요 사유가 가장 먼저 온다', () {
      final tasks = buildPersonTasks([
        _p('a', hanja: '崔海斗', hangul: '최해두'),
        _p('b',
            hanja: '崔海山',
            hangul: '최해산',
            sega: 30,
            birthLunar: '甲子正月一日',
            rawText: '子海山 甲子生',
            reviewFlags: ['날짜 범위 이상(확인 필요)']),
      ]);
      expect(tasks.first.kind, PersonTaskKind.reviewFlag);
      expect(tasks.first.personId, 'b');
    });

    test('정보가 다 있는 인물은 할 일이 없다', () {
      final tasks = buildPersonTasks([
        _p('a',
            hanja: '崔海斗',
            hangul: '최해두',
            sega: 30,
            birthLunar: '甲子正月一日',
            rawText: '子海斗 甲子生'),
      ]);
      expect(tasks, isEmpty);
    });

    test('한자만 있고 한글 음이 없으면 할 일로 알린다', () {
      final tasks = buildPersonTasks([
        _p('a', hanja: '崔龘', sega: 30, birthLunar: '甲子生', rawText: '子龘'),
      ]);
      expect(tasks.map((t) => t.kind),
          contains(PersonTaskKind.missingHangul));
    });

    test('세대·출생·출처가 없으면 각각 알린다', () {
      final tasks = buildPersonTasks([
        _p('a', hanja: '崔海斗', hangul: '최해두'),
      ]);
      final kinds = tasks.map((t) => t.kind).toSet();
      expect(kinds, contains(PersonTaskKind.missingSega));
      expect(kinds, contains(PersonTaskKind.missingBirth));
      expect(kinds, contains(PersonTaskKind.missingSource));
    });
  });

  group('중복 후보', () {
    test('이름과 세대가 같으면 후보로 올리고 근거를 남긴다', () {
      final dups = findDuplicateCandidates([
        _p('a', hanja: '崔海斗', hangul: '최해두', sega: 30),
        _p('b', hanja: '崔海斗', hangul: '최해두', sega: 30),
      ]);
      expect(dups, hasLength(1));
      expect(dups.single.reasons.join(' '), contains('30세'));
    });

    test('이름만 같은 동명이인은 후보로 올리지 않는다', () {
      final dups = findDuplicateCandidates([
        _p('a', hanja: '崔海斗', hangul: '최해두', sega: 28),
        _p('b', hanja: '崔海斗', hangul: '최해두', sega: 32),
      ]);
      expect(dups, isEmpty);
    });

    test('이름이 다르면 후보가 아니다', () {
      final dups = findDuplicateCandidates([
        _p('a', hanja: '崔海斗', hangul: '최해두', sega: 30, birthLunar: '甲子生'),
        _p('b', hanja: '崔海山', hangul: '최해산', sega: 30, birthLunar: '甲子生'),
      ]);
      expect(dups, isEmpty);
    });

    test('배우자까지 같으면 점수가 더 높다', () {
      final dups = findDuplicateCandidates([
        _p('a', hanja: '崔海斗', hangul: '최해두', sega: 30),
        _p('b', hanja: '崔海斗', hangul: '최해두', sega: 30),
        _p('c',
            hanja: '崔海斗',
            hangul: '최해두',
            sega: 30,
            spouseHanja: '金氏',
            birthLunar: '甲子生'),
        _p('d',
            hanja: '崔海斗',
            hangul: '최해두',
            sega: 30,
            spouseHanja: '金氏',
            birthLunar: '甲子生'),
      ]);
      expect(dups.first.a.id, 'c');
      expect(dups.first.b.id, 'd');
    });
  });
}
