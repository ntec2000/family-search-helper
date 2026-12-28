import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/genealogy.dart';
import 'package:family_search_helper/services/review_queue.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/services/ocr_text_normalizer.dart';

/// v3.4 — Peter 샘플(固城李氏 思菴公派譜 14명) 분석 결과 회귀 테스트.
///
/// 샘플에서 확인된 오류:
/// - 성(姓)이 "이 邊"처럼 한글·한자가 어긋나게 붙음
/// - 賢東/顯五/聖甲의 이름 첫 음절(현·현·성)을 성으로 떼어 냄
/// - 字良甫·甲子十·二 같은 구조 표기가 본명으로 저장됨
/// - 字가 세 글자까지 잡혀 뒤 글자까지 먹음(字良甫丁, 字君平士)
/// - 배우자 交河虛氏의 본관이 분리되지 않음
/// - 처가 이름이 다음 표기까지 먹음(曾祖尙字君, 祖東憶曾)
/// - 사위 이름 4자(李集權軀, 尹航秀圖)가 표시 없이 저장됨
List<String> flags(Person p) =>
    [for (final f in ReviewQueue.flagsFor(p, [p])) f.kind];

void main() {
  group('가문 성씨 감지 — 배우자 氏를 가문으로 잡지 않는다', () {
    test('머리말 제목의 李氏만 인정', () {
      final clan =
          Genealogy.detectClanSurname('固城李氏思菴公派譜 子炳吉 配原州邊氏');
      expect(clan?.$1, '李');
      expect(clan?.$2, '이');
    });

    test('머리말이 없으면 배우자 邊氏로 추측하지 않는다', () {
      expect(Genealogy.detectClanSurname('子炳吉 配原州邊氏 父國聖'), isNull);
    });

    test('한글 성만 입력하면 한자 성을 감지값으로 채우지 않는다', () {
      final p = JokboParser.parse('子炳吉 配原州邊氏',
              clanHangulOverride: '이')
          .first;
      expect(p.surnameHangul, '이');
      expect(p.surnameHanja, isNull); // 邊이 붙으면 안 된다
    });

    test('성씨 쌍이 어긋나면 한자 쪽을 비운다', () {
      final pair = Genealogy.sanitizeSurnamePair('邊', '이');
      expect(pair.$1, '');
      expect(pair.$2, '이');
      final ok = Genealogy.sanitizeSurnamePair('李', '이');
      expect(ok.$1, '李');
    });
  });

  group('이름 첫 음절을 성으로 떼지 않는다 (상속 성씨 우선)', () {
    test('賢東/현동 + 상속 이 → 성 이, 이름 현동', () {
      final np = Genealogy.split(
          hanja: '賢東',
          hangul: '현동',
          fallbackSurnameHanja: '李',
          fallbackSurnameHangul: '이');
      expect(np.surnameHangul, '이');
      expect(np.surnameHanja, '李');
      expect(np.givenHangul, '현동');
      expect(np.givenHanja, '賢東');
    });

    test('顯五/현오, 聖甲/성갑도 이름 통째로', () {
      for (final (hj, hg) in [('顯五', '현오'), ('聖甲', '성갑')]) {
        final np = Genealogy.split(
            hanja: hj,
            hangul: hg,
            fallbackSurnameHanja: '李',
            fallbackSurnameHangul: '이');
        expect(np.surnameHangul, '이');
        expect(np.givenHangul, hg);
      }
    });

    test('파서에서도 賢東의 성은 이', () {
      final p =
          JokboParser.parse('固城李氏思菴公派譜 子賢東 配交河盧氏 丁亥生').first;
      expect(p.surnameHanja, '李');
      expect(p.surnameHangul, '이');
      expect(p.nameHanja, '賢東');
    });
  });

  // 통합본(v3.6): 이름을 읽지 못한 구획은 빈 이름의 인물을 만들지 않고,
  // 원문 그대로 '미분류 구획'에 남겨 사람이 확인하게 한다.
  group('구조 표기를 본명으로 저장하지 않는다', () {
    for (final block in [
      '子字良甫丁未生',
      '子甲子十月二十八日卒 配原州邊氏 曾祖判官尙字君平',
      '子二出系寅東后',
    ]) {
      test('$block — 인물로 만들지 않고 원문을 남긴다', () {
        expect(JokboParser.parse('固城李氏思菴公派譜 $block'), isEmpty);
        expect(JokboParser.unparsedRegions([block]).join(), contains(block));
      });
    }

    test('이름 3자는 표시만 하고 지우지 않는다', () {
      final p = JokboParser.parse('固城李氏思菴公派譜 子權童輯 字君平').first;
      expect(p.nameHanja, '權童輯');
      expect(p.ja, '君平');
      expect(p.surnameHangul, '이'); // 權을 성으로 떼지 않는다
      expect(flags(p), isNotEmpty);
    });
  });

  group('배우자·처가·사위', () {
    test('交河盧氏 — 본관과 성씨 분리', () {
      final p =
          JokboParser.parse('固城李氏思菴公派譜 子賢東 配交河盧氏 丁亥生').first;
      expect(p.spouseBongwan, '交河');
      expect(p.spouseHanja, '交河盧氏');
      expect(p.spouseBirth, contains('丁亥'));
    });

    test('交河虛氏 — 성씨 글자 불확실하면 원문 보존 + 확인 필요', () {
      final p =
          JokboParser.parse('固城李氏思菴公派譜 子賢東 配交河虚氏 丁亥生').first;
      expect(p.spouseBongwan, isNull);
      expect(p.spouseHanja, '交河虛氏'); // 盧로 추측해 바꾸지 않는다
      expect(flags(p), isNotEmpty);
    });

    test('처가 이름은 다음 구조 표기 앞에서 끊긴다', () {
      final p = JokboParser.parse(
              '固城李氏思菴公派譜 子核 配坡平尹氏 乙巳生 父光岳祖東憶曾祖通政道經')
          .first;
      expect(p.spouseFather, '光岳');
      expect(p.spouseGrandfather, '東憶'); // 曾까지 먹지 않는다
      expect(p.spouseGreatGrandfather, '道經'); // 通政 제거
    });

    test('사위 이름 4자는 병합 의심으로 표시', () {
      final p =
          JokboParser.parse('固城李氏思菴公派譜 女尹航秀圖金海人').first;
      expect(p.gender, 'F');
      expect(p.surnameHanja, '李');
      expect(p.spouseBongwan, '金海');
      expect(flags(p), isNotEmpty);
    });
  });

  group('OCR 정규화 — 이체자', () {
    test('간체자만 되돌리고 인쇄에 쓰인 이체자는 보존한다', () {
      expect(OcrTextNormalizer.normalize('豊壤趙氏 尙虚卢'), '豊壤趙氏 尙虛盧');
    });
  });
}
