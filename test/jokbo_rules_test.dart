import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/services/jokbo_rules.dart';

void main() {
  group('족보 번역 규칙 — 숫자·날짜', () {
    test('한자 숫자: 初七·廿·念·卅·二十一', () {
      expect(JokboRules.hanjaNumber('初七'), 7);
      expect(JokboRules.hanjaNumber('廿'), 20);
      expect(JokboRules.hanjaNumber('念'), 20);
      expect(JokboRules.hanjaNumber('卅'), 30);
      expect(JokboRules.hanjaNumber('二十一'), 21);
      expect(JokboRules.hanjaNumber('十'), 10);
      expect(JokboRules.hanjaNumber('二一'), isNull); // 자리 나열은 해석 안 함
    });

    test('전통 월 이름과 범위 검증', () {
      expect(JokboRules.monthNumber('正'), 1);
      expect(JokboRules.monthNumber('冬'), 11);
      expect(JokboRules.monthNumber('臘'), 12);
      expect(JokboRules.monthNumber('十三'), isNull);
      expect(JokboRules.dayNumber('卅'), 30);
      expect(JokboRules.dayNumber('三十一'), isNull);
    });

    test('간지 조합 유효성', () {
      expect(JokboRules.isValidGanzhi('甲子'), true);
      expect(JokboRules.isValidGanzhi('乙丑'), true);
      expect(JokboRules.isValidGanzhi('甲丑'), false);
      expect(JokboRules.isValidGanzhi('乙子'), false);
    });
  });

  group('족보 번역 규칙 — 좌향', () {
    test('정반대 좌향만 해석한다', () {
      expect(JokboRules.orientationLabel('子', '午'), contains('子坐午向'));
      expect(JokboRules.orientationLabel('壬', '丙'), contains('壬坐丙向'));
      expect(JokboRules.orientationLabel('子', '卯'), isNull);
    });
  });

  group('족보 번역 규칙 — 세로 읽기 순서', () {
    test('오른쪽 열부터, 열 안에서는 위에서 아래로', () {
      // (이름, left, top) — 오른쪽 열 x=200, 왼쪽 열 x=100
      final items = <(String, double, double)>[
        ('왼아래', 100, 50),
        ('오른아래', 200, 50),
        ('왼위', 100, 0),
        ('오른위', 200, 0),
      ];
      final ordered = JokboRules.sortVertical(items,
          left: (e) => e.$2,
          top: (e) => e.$3,
          width: (_) => 20,
          height: (_) => 20);
      expect(ordered.map((e) => e.$1).toList(),
          ['오른위', '오른아래', '왼위', '왼아래']);
    });
  });

  group('족보 파서 — 규칙 적용', () {
    test('전통 월·윤달·초일 날짜를 읽는다', () {
      final p = JokboParser.parse('子在源 二十世 甲子閏三月初七日生 庚申臘月卅日卒')
          .first;
      expect(p.birthDateLunar, contains('윤3월 7일'));
      expect(p.deathDateLunar, contains('12월 30일'));
    });

    test('불가능한 간지는 비우고 확인 필요로 표시한다', () {
      final p = JokboParser.parse('子在源 二十世 甲丑生').first;
      expect(p.birthDateLunar, isNull);
      expect(p.reviewFlags, contains(ReviewFlag.impossibleGanzhi));
      expect(p.note, contains('원문 보존'));
    });

    test('범위 밖 날짜는 비우고 확인 필요로 표시한다', () {
      final p = JokboParser.parse('子在源 二十世 甲子十三月一日生').first;
      expect(p.birthDateLunar, isNull);
      expect(p.reviewFlags, contains(ReviewFlag.invalidDate));
    });

    test('합폄 뒤 좌향도 읽고, 정반대가 아니면 확인 필요', () {
      final ok = JokboParser.parse('子賢東 二十四世 墓謹峴合窆壬坐丙向').first;
      expect(ok.burialOrientation, contains('壬坐丙向'));
      expect(ok.note, contains('합폄'));
      final bad = JokboParser.parse('子賢東 二十四世 墓謹峴子坐卯向').first;
      expect(bad.reviewFlags, contains(ReviewFlag.orientationMismatch));
      expect(bad.burialOrientation, '子坐卯向'); // 원문 보존
    });

    test('딸 본인 이름 + 夫 + 남편 표기를 보존한다', () {
      final p = JokboParser.parse('固城李氏 女英姬夫金免傑 二十一世').first;
      expect(p.gender, 'F');
      expect(p.nameHanja, '英姬');
      expect(p.spouseHanja, '金免傑');
      expect(p.sega, 21);
    });

    test('女夫는 사위로 단정하지 않는다', () {
      final p = JokboParser.parse('固城李氏 女女夫金免傑').first;
      expect(p.reviewFlags, contains(ReviewFlag.ambiguousDaughter));
    });

    test('입양·무후·이어짐은 메모와 확인 필요만 남긴다', () {
      final p = JokboParser.parse('子承勳 二十三世 出繼顯龍后 無后 見上').first;
      expect(p.reviewFlags, contains(ReviewFlag.adoption));
      expect(p.reviewFlags, contains(ReviewFlag.noSuccessor));
      expect(p.reviewFlags, contains(ReviewFlag.continuation));
      expect(p.fatherId, isNull); // 관계를 자동으로 잇지 않음
    });

    test('향년과 네모 표기를 보존한다', () {
      final p = JokboParser.parse('子在源 二十世 甲子生 庚申卒 享年七十八歲 墓□山')
          .first;
      expect(p.note, contains('享年'));
      expect(p.note, contains('78세'));
      expect(p.reviewFlags, contains(ReviewFlag.missingName));
    });

    test('세 표기가 없으면 확인 필요', () {
      final p = JokboParser.parse('子在源 甲子生').first;
      expect(p.sega, isNull);
      expect(p.reviewFlags, contains(ReviewFlag.missingSega));
    });
  });
}
