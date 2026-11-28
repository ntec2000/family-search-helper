import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/genealogy.dart';
import 'package:family_search_helper/services/lunar_service.dart';

void main() {
  group('자와 호 필드 경계', () {
    test('자 뒤의 출생 기록이 자 이름에 포함되지 않는다', () {
      final people = JokboParser.parse('子格 字良甫丁未生');
      expect(people, hasLength(1));
      expect(people.single.nameHanja, '格');
      expect(people.single.ja, '良甫');
    });

    test('두 인물의 자와 출생 간지가 서로 섞이지 않는다', () {
      final people = JokboParser.parse(
          '子格 字良甫 丁未生 子核 字仲甫 乙丑生');
      expect(people, hasLength(2));
      expect(people[0].nameHanja, '格');
      expect(people[0].ja, '良甫');
      expect(people[0].birthDateLunar, contains('丁未'));
      expect(people[1].nameHanja, '核');
      expect(people[1].ja, '仲甫');
      expect(people[1].birthDateLunar, contains('乙丑'));
    });

    test('호 뒤의 사망 기록이 호에 포함되지 않는다', () {
      final people = JokboParser.parse('子格 號松軒庚申卒');
      expect(people, hasLength(1));
      expect(people.single.ho, '松軒');
    });
  });

  group('인물별 필드 혼합 방지', () {
    test('딸 표기 공백과 차례를 제거하고 사위 이름과 본관을 분리한다', () {
      for (final text in ['女金永洙 安東人', '女 二 金永洙\t安東人']) {
        final person = JokboParser.parse(text).single;
        expect(person.spouseHanja, '金永洙');
        expect(person.spouseBongwan, '安東');
      }
    });

    test('본관만 있는 딸 표기에 사위 이름을 만들지 않는다', () {
      final person = JokboParser.parse('女 二 安東人').single;
      expect(person.spouseHanja, isNull);
      expect(person.spouseBongwan, '安東');
    });

    test('딸의 사위 이름에 뒤따르는 사망 및 묘지 정보가 섞이지 않는다', () {
      final people = JokboParser.parse('女金永洙 安東人 卒 墓山 子格 字良甫');
      expect(people, hasLength(2));
      expect(people.first.spouseHanja, '金永洙');
      expect(people.first.spouseBongwan, '安東');
      expect(people.first.rawText, contains('卒 墓山'));
      expect(people.last.nameHanja, '格');
    });
  });

  group('인물 경계 오인식 방지', () {
    test('좌향 子坐午向의 子는 새로운 인물이 아니다', () {
      final people = JokboParser.parse('子格 字良甫 墓山子坐午向 子核 字仲甫');
      expect(people, hasLength(2));
      expect(people[0].nameHanja, '格');
      expect(people[1].nameHanja, '核');
    });

    test('간지 甲子는 인물 시작으로 분리하지 않는다', () {
      final people = JokboParser.parse('子格 甲子生 子核 乙丑生');
      expect(people, hasLength(2));
      expect(people[0].birthDateLunar, contains('甲子'));
      expect(people[1].birthDateLunar, contains('乙丑'));
    });
  });

  group('세로 OCR 날짜 정규화 회귀', () {
    test('숫자 한자로 끝나는 이름과 세대 표기 사이의 공백은 보존한다', () {
      final people = JokboParser.parse('子 顯五 二十二世 庚午生');
      expect(people.single.nameHanja, '顯五');
      expect(people.single.sega, 22);
    });
    test('간지·날짜 글자 사이 공백을 복원한다', () {
      final people = JokboParser.parse(
          '子在源 甲 子 年 十 一 月 十 日 生 乙 丑 年 九 月 十 二 日 卒');
      expect(people, hasLength(1));
      expect(people.single.birthDateLunar, '甲子年 十一月十日 生');
      expect(people.single.deathDateLunar, '乙丑年 九月十二日 卒');
    });

    test('윤월·정월·아라비아 숫자 날짜를 보존한다', () {
      final people = JokboParser.parse(
          '子在源 乙未年正月初十日生 庚午年閏6月23日卒');
      expect(people.single.birthDateLunar, contains('正月初十日'));
      expect(people.single.deathDateLunar, contains('閏6月23日'));
    });
  });
  // 주의: HanjaDict 는 rootBundle 의존이라 순수 Dart 테스트에서는 로드되지 않는다.
  // 따라서 한글 음 변환(toHangul)은 항등(원문 유지)으로 동작하므로,
  // 아래 검증은 한자/구조 필드 위주로 단언한다. (Genealogy 의 성씨 맵은 사전 비의존)

  group('만세력', () {
    test('乙卯 연도 추정', () {
      final years = LunarService.estimateYearsFromGanzhi('乙卯');
      expect(years, contains(1915));
      expect(years, contains(1975));
    });

    test('양력 → 음력 + 干支', () {
      final r = LunarService.solarToLunar(DateTime(1929, 11, 7));
      expect(r['ganzhi_year'], '己巳');
      expect(r['animal'], '蛇');
    });

    test('干支 유효성', () {
      expect(LunarService.isValidGanzhi('乙卯'), true);
      expect(LunarService.isValidGanzhi('甲丑'), false);
      expect(LunarService.isValidGanzhi('癸亥'), true);
      expect(LunarService.isValidGanzhi('XY'), false);
      for (var stem = 0; stem < LunarService.tianGan.length; stem++) {
        for (var branch = 0; branch < LunarService.diZhi.length; branch++) {
          final text = '${LunarService.tianGan[stem]}${LunarService.diZhi[branch]}';
          expect(LunarService.isValidGanzhi(text),
              LunarService.normalizeGanzhi(text) != null, reason: text);
        }
      }
    });
  });

  group('가문 성씨 자동 감지', () {
    test('固城李氏 → 李/이', () {
      final clan = Genealogy.detectClanSurname('固城李氏 思菴公派譜 二十世 子昃');
      expect(clan, isNotNull);
      expect(clan!.$1, '李');
      expect(clan.$2, '이');
    });

    test('이름 마지막 한자를 배우자 성씨로 오인하지 않는다', () {
      expect(Genealogy.spouseSurname('金英李'), isNull);
      expect(Genealogy.spouseSurname('東方氏'), ('東方', '동방'));
      expect(Genealogy.spouseSurname('延安東方氏'), isNull);
    });
    test('장인의 성씨가 이미 있으면 중복하지 않는다', () {
      expect(Genealogy.surnamePrefixedName('永復', '趙'), '趙永復');
      expect(Genealogy.surnamePrefixedName('趙永復', '趙'), '趙永復');
    });

    test('처가 성씨 추출 (原州邊氏 → 邊/변)', () {
      final ss = Genealogy.spouseSurname('原州邊氏');
      expect(ss, isNotNull);
      expect(ss!.$1, '邊');
      expect(ss.$2, '변');
    });
  });

  group('족보 파서 (子在源 단순 표기)', () {
    test('출생·사망·배우자·장인·묘', () {
      // 墓 는 본인부(配 앞)에 위치
      const text =
          '子在源 字古元 乙未十一月十日生 乙丑九月十二日卒 墓楊口郡東面 配密陽朴氏父重建';
      final p = JokboParser.parse(text).first;
      expect(p.gender, 'M');
      expect(p.nameHanja, '在源');
      expect(p.ja, '古元');
      expect(p.birthDateLunar, contains('乙未'));
      expect(p.deathDateLunar, contains('乙丑'));
      expect(p.spouseHanja, contains('朴氏'));
      expect(p.spouseFather, '重建');
      expect(p.burialPlace, contains('楊口郡'));
    });
  });

  group('v2.3 시뮬레이션 — 固城李氏 思菴公派譜 224면', () {
    // 본 페이지를 평문(세로→가로 정렬)으로 선형화한 OCR 모사 텍스트
    const page = '固城李氏 思菴公派譜 '
        '子昃 二十世 字汝明 甲子生 墓固城南山 '
        '配原州邊氏 父國聖 祖同知 曾祖判官尙 外祖文化柳承春 '
        '子格 二十一世 壬辰生 '
        '子核 二十一世 乙未生 '
        '女權頭 安東人 '
        '女金免傑 金海人 '
        '女李集 全州人';

    final list = JokboParser.parse(page);

    test('인물 수 (아들 3 + 딸 3 = 6)', () {
      expect(list.length, 6);
    });

    test('[20世] 昃 — 配(처가) 계열이 배우자 필드로 귀속', () {
      final p = list.firstWhere((e) => e.nameHanja == '昃');
      expect(p.gender, 'M');
      expect(p.sega, 20);
      expect(p.ja, '汝明');
      expect(p.birthDateLunar, contains('甲子'));
      expect(p.burialPlace, contains('固城南山'));
      // 본관 + 氏
      expect(p.spouseBongwan, '原州');
      expect(p.spouseHanja, contains('邊氏'));
      // 처가 계열
      expect(p.spouseFather, '國聖'); // 장인 (변국성)
      expect(p.spouseGrandfather, '同知'); // 장인의 부
      expect(p.spouseGreatGrandfather, '尙'); // 判官(관직) 제거 → 尙(변상) // 처증조
      expect(p.spouseMaternalGrandfather, '柳承春'); // 文化(본관) 제거 → 류승춘 // 처외조
      // 본인 성씨는 가문 성(李/이) 상속
      expect(p.surnameHanja, '李');
      expect(p.surnameHangul, '이');
    });

    test('[21世] 格 — 단순 干支生 + 가문 성씨 상속', () {
      final p = list.firstWhere((e) => e.nameHanja == '格');
      expect(p.gender, 'M');
      expect(p.birthDateLunar, contains('壬辰'));
      expect(p.surnameHanja, '李'); // 이격
      expect(p.surnameHangul, '이');
    });

    test('女 항목 = 사위(남편), 딸은 이름 없이 가문 성(이씨)', () {
      final daughters = list.where((e) => e.gender == 'F').toList();
      expect(daughters.length, 3);
      for (final d in daughters) {
        expect(d.nameHanja, ''); // 딸 본인은 이름 없음
        expect(d.surnameHanja, '李'); // 아버지(가문) 성 → 이씨
      }
      final kim = daughters.firstWhere((e) => e.spouseHanja == '金免傑');
      expect(kim.spouseBongwan, '金海'); // 사위 본관 (金海人)
      final kwon = daughters.firstWhere((e) => e.spouseHanja == '權頭');
      expect(kwon.spouseBongwan, '安東');
      final lee = daughters.firstWhere((e) => e.spouseHanja == '李集');
      expect(lee.spouseBongwan, '全州');
    });
  });

  group('v2.4 전체 페이지 시뮬레이션 — 固城李氏 思菴公派譜 224면', () {
    const page = '固城李氏 思菴公派譜 '
        '子 四 昃 二十世 字良甫 丁未生 庚申八月三日卒 '
        '配原州邊氏 壬戌生 甲子十月二十八日卒 父國聖 祖同知 曾祖判官尙 外祖文化柳承春 '
        '子 格 二十一世 字君平 壬辰生 配豊壤趙氏 癸巳生 父永復 '
        '子 聖甲 二十二世 甲子生 '
        '子 核 二十一世 字君實 丁酉生 忌三月五日 墓白石面鶴洞 '
        '配坡平尹氏 乙巳生 父光岳 祖東憶 曾祖通政道經 外祖濟州高 '
        '女 權頭 '
        '子 顯五 二十二世 字行之 庚午生 配原州元氏 甲戌生 父載億 '
        '女 權龜壽 '
        '女 李集 安東人 '
        '子 承烈 二十三世 字聖模 辛丑生 配務安朴氏 癸卯生 父基豊 祖奎秀 曾祖師元 外祖丁若萬 '
        '子 二 承勳 二十三世 出系顯龍后 '
        '女 安東人 '
        '女 全州人 '
        '子 賢東 二十四世 字致安 癸酉生 庚午十二月十六日卒 墓謹峴壬坐合窆 '
        '配交河盧氏 丁亥生 忌四月十三日 父愼 '
        '子 炳吉 二十五世 '
        '子 二 炳旭 出系寅東后 '
        '子 三 炳烈 '
        '子 四 炳直 '
        '女 金免傑 金海人 '
        '女 尹兢秀';

    final list = JokboParser.parse(page);
    Person byName(String n) => list.firstWhere((e) => e.nameHanja == n);

    test('전체 인물 수 = 19 (아들 12 + 딸 7)', () {
      expect(list.length, 19);
      expect(list.where((e) => e.gender == 'M').length, 12);
      expect(list.where((e) => e.gender == 'F').length, 7);
    });

    test('[20世] 昃 — 字·생졸·世·配 처가 계열', () {
      final p = byName('昃');
      expect(p.sega, 20);
      expect(p.ja, '良甫');
      expect(p.birthDateLunar, contains('丁未'));
      expect(p.deathDateLunar, contains('庚申'));
      expect(p.spouseBongwan, '原州');
      expect(p.spouseHanja, contains('邊氏'));
      expect(p.spouseBirth, contains('壬戌'));
      expect(p.spouseDeath, contains('甲子'));
      expect(p.spouseFather, '國聖');
      expect(p.spouseGrandfather, '同知');
      expect(p.spouseGreatGrandfather, '尙'); // 判官(관직) 제거 → 尙(변상)
      expect(p.spouseMaternalGrandfather, '柳承春'); // 文化(본관) 제거 → 류승춘
      expect(p.surnameHanja, '李');
      // v2.5 — 차례(四子=넷째 아들) + 字(관례명)는 메모에 기록
      expect(p.note, contains('넷째 아들'));
      expect(p.note, contains('字'));
    });

    test('[21世] 格 — 世·단순 干支生·성씨 상속', () {
      final p = byName('格');
      expect(p.sega, 21);
      expect(p.birthDateLunar, contains('壬辰'));
      expect(p.spouseFather, '永復');
      expect(p.surnameHanja, '李');
      expect(p.surnameHangul, '이');
    });

    test('[21世] 核 — 忌(연도미상)·墓·처가 계열', () {
      final p = byName('核');
      expect(p.birthDateLunar, contains('丁酉'));
      expect(p.deathDateLunar, contains('忌'));
      expect(p.burialPlace, contains('白石面'));
      expect(p.spouseFather, '光岳');
      expect(p.spouseGrandfather, '東憶');
      expect(p.spouseGreatGrandfather, '道經'); // 通政(품계) 제거 → 윤도경
      expect(p.spouseMaternalGrandfather, '高'); // 濟州(본관) 제거 → 고씨
    });

    test('[23世] 承勳 — 出系 특이사항(이름은 承勳, 出 미포함)', () {
      final p = byName('承勳');
      expect(p.note, isNotNull);
      expect(p.note, contains('出系'));
      expect(p.note, contains('顯龍'));
      expect(p.surnameHanja, '李');
    });

    test('[25世] 炳旭 — 出系 寅東后', () {
      final p = byName('炳旭');
      expect(p.note, contains('寅東'));
      expect(p.note, contains('둘째 아들')); // v2.5 차례(二子)
      // 다른 25세 아들들도 정상 인식
      expect(list.any((e) => e.nameHanja == '炳吉'), true);
      expect(list.any((e) => e.nameHanja == '炳烈'), true);
      expect(list.any((e) => e.nameHanja == '炳直'), true);
    });

    test('[24世] 賢東 — 卒·墓(좌향·합폄)', () {
      final p = byName('賢東');
      expect(p.deathDateLunar, contains('庚午'));
      expect(p.burialPlace, contains('謹峴'));
      expect(p.spouseFather, '愼'); // 노신 (단자 이름)
    });

    test('女 = 사위 + 본관 분리, 딸은 이름 없이 가문 성(이씨)', () {
      final daughters = list.where((e) => e.gender == 'F').toList();
      expect(daughters.length, 7);
      for (final d in daughters) {
        expect(d.nameHanja, '');
        expect(d.surnameHanja, '李'); // 이씨
      }
      // 사위 이름 + 본관
      expect(daughters.firstWhere((e) => e.spouseHanja == '權頭').spouseBongwan, isNull);
      expect(daughters.firstWhere((e) => e.spouseHanja == '李集').spouseBongwan, '安東');
      expect(daughters.firstWhere((e) => e.spouseHanja == '金免傑').spouseBongwan, '金海');
      expect(daughters.firstWhere((e) => e.spouseHanja == '尹兢秀').spouseHanja, '尹兢秀');
      // 사위 이름 미상(본관만): 安東人 / 全州人 → spouseHanja null
      final nameless = daughters.where((e) => e.spouseHanja == null).toList();
      expect(nameless.length, 2);
      final bongwans = nameless.map((e) => e.spouseBongwan).toSet();
      expect(bongwans.contains('安東'), true);
      expect(bongwans.contains('全州'), true);
    });
  });


  group('v3.0 시뮬레이션 — 차례(형제 순서) 규칙 전수 검증 [固城李氏 思菴公派譜 224면]', () {
    // 실제 이미지(224면)를 규칙대로 선형화한 OCR 모사 텍스트.
    // 차례 한자(二·三·四)는 子 와 이름 사이에 표기된다. 장남은 숫자 생략.
    // 작업 성씨가 확인된 딸은 현재 분석 쪽의 女 등장 순서를 작업 순번으로 표시한다.
    const page = '固城李氏 思菴公派譜 '
        '子 四 昃 二十世 字良甫 丁未生 配原州邊氏 父國聖 '
        '女 權頭 安東人 '
        '子 格 二十一世 壬辰生 '
        '子 聖甲 二十二世 甲子生 '
        '子 二 核 二十一世 丁酉生 配坡平尹氏 父光岳 '
        '女 權龜壽 安東人 '
        '女 李集 全州人 '
        '子 顯五 二十二世 庚午生 '
        '子 承烈 二十三世 辛丑生 '
        '子 二 承勳 二十三世 出系顯龍后 '
        '子 賢東 二十四世 癸酉生 配交河盧氏 父愼 '
        '子 炳吉 二十五世 '
        '子 二 炳旭 出系寅東后 '
        '子 三 炳烈 '
        '子 四 炳直 '
        '女 金免傑 金海人 '
        '女 尹兢秀 海平人';

    final list = JokboParser.parse(page);
    Person son(String n) => list.firstWhere((e) => e.nameHanja == n);
    Person dau(String husband) =>
        list.firstWhere((e) => e.gender == 'F' && e.spouseHanja == husband);

    test('아들 차례는 명시된 숫자만 반영', () {
      expect(son('昃').relation, '넷째아들'); // 四
      expect(son('格').relation, '순서 미상아들'); // 숫자 생략은 순서 미상
      expect(son('聖甲').relation, '순서 미상아들');
      expect(son('核').relation, '둘째아들'); // 二
      expect(son('顯五').relation, '순서 미상아들');
      expect(son('承烈').relation, '순서 미상아들');
      expect(son('承勳').relation, '둘째아들'); // 二
      expect(son('賢東').relation, '순서 미상아들');
      expect(son('炳吉').relation, '순서 미상아들');
      expect(son('炳旭').relation, '둘째아들'); // 二
      expect(son('炳烈').relation, '셋째아들'); // 三
      expect(son('炳直').relation, '넷째아들'); // 四
    });

    test('작업 성씨가 확인된 딸 차례는 현재 쪽의 女 등장 순서로 표시한다', () {
      expect(dau('權頭').relation, '첫째딸');
      expect(dau('權龜壽').relation, '둘째딸');
      expect(dau('李集').relation, '셋째딸');
      expect(dau('金免傑').relation, '넷째딸');
      expect(dau('尹兢秀').relation, '다섯째딸');
      expect(dau('權頭').note, contains('등장 순서'));
    });

    test('본인 이름 = 가문 성 + 이름 (李 상속), 딸은 이름 없이 이씨', () {
      expect(son('昃').surnameHanja, '李');
      expect(son('昃').surnameHangul, '이');
      for (final d in list.where((e) => e.gender == 'F')) {
        expect(d.nameHanja, '');
        expect(d.surnameHanja, '李');
      }
    });

    test('出系(출계) 특이사항이 메모에 기록된다', () {
      expect(son('承勳').note, contains('出系'));
      expect(son('承勳').note, contains('顯龍'));
      expect(son('炳旭').note, contains('寅東'));
    });

    test('配(처가) 계열은 배우자 필드로 귀속된다', () {
      expect(son('昃').spouseBongwan, '原州');
      expect(son('昃').spouseHanja, contains('邊氏'));
      expect(son('昃').spouseFather, '國聖');
      expect(son('核').spouseFather, '光岳');
      expect(son('賢東').spouseFather, '愼');
    });
  });

}
