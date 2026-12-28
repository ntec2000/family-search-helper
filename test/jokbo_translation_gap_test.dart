import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/genealogy.dart';
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/services/jokbo_reading.dart';
import 'package:family_search_helper/services/narrative_export.dart';
import 'package:family_search_helper/services/ocr_text_normalizer.dart';
import 'package:family_search_helper/services/person_merge.dart';
import 'package:family_search_helper/services/person_tasks.dart';
import 'package:family_search_helper/services/review_queue.dart';

/// 번역 규칙 문서에서 확인된 앱과 정리본의 차이. 이름은 지어낸 예시를 쓴다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HanjaDict.instance.load());
  Person one(String text) => JokboParser.parse(text,
      clanHanjaOverride: '李', clanHangulOverride: '이').single;
  List<String> kinds(Person p) =>
      [for (final f in ReviewQueue.flagsFor(p, [p])) f.kind];

  test('저장된 기일(연도 미상)을 풀이한다', () {
    final p = one('子遠 忌四月十三日');
    expect(p.deathDateLunar, '忌 四月十三日 (연도 미상)');
    expect(JokboReading.any(p.deathDateLunar), '기일 4월 13일');
    expect(JokboReading.any('甲子年 二月念五日 卒'), '갑자년 2월 25일 사망');
    expect(JokboReading.any('甲子年 二月卅日 卒'), '갑자년 2월 30일 사망');
  });

  test('합폄·각장이 뒤에 붙은 좌향도 풀이한다', () {
    expect(JokboReading.any('谷里壬坐合窆'),
        '임좌 (북쪽을 등짐) · 합폄(부부 합장)');
    expect(JokboReading.any('梅洞各葬'), '각장(따로 모심)');
    expect(JokboReading.any('梅洞'), isNull);
  });

  test('본관은 알려진 지명일 때만 나누고 한 번만 출력한다', () {
    expect(Genealogy.originOfClanLabel('光山金氏'), '光山');
    expect(Genealogy.originOfClanLabel('咸悅南宮氏'), '咸悅');
    expect(Genealogy.originOfClanLabel('孺人金氏'), isNull);
    expect(Genealogy.originOfClanLabel('南宮氏'), isNull);
    final p = one('子遠 配光山金氏 父廷觀');
    expect(p.spouseBongwan, '光山');
    final text = NarrativeExport.build([p]);
    expect(text, contains('光山金氏'));
    expect(text, isNot(contains('光山 光山')));
  });

  test('外祖 앞의 聘은 증조부 이름의 끝 글자로 보존한다', () {
    final p = one('子遠 配原州元氏 父仁 祖同知珍 曾祖判官尚聘外祖文化柳承春');
    expect(p.spouseGreatGrandfather, '尚聘');
    expect(p.spouseMaternalGrandfather, '柳承春');
    expect(p.spouseGrandfather, '珍');
    expect(p.note, contains('同知珍'));
    // 다른 처가 항목도 聘으로 시작하면 표지로 읽는다.
    final marked = one('子遠 配原州元氏 聘父仁 聘曾祖尚文 聘外祖柳承春');
    expect(marked.spouseGreatGrandfather, '尚文');
    expect(marked.spouseMaternalGrandfather, '柳承春');
  });

  test('若은 약으로 읽는다', () => expect(HanjaDict.instance.toHangul('若萬'), '약만'));

  group('딸 본인 이름 + 夫 + 남편', () {
    test('딸과 남편을 나누고 서로의 생졸을 섞지 않는다', () {
      final p = one('女貞淑 정숙 生丁酉1957년 陽5월7일 夫 전주이대한(全州李大韓) 生 甲午 1954년 陰3월2일');
      expect(p.nameHanja, '貞淑');
      expect(p.surnameHanja, '李');
      expect(p.spouseHanja, '李大韓');
      expect(p.spouseBongwan, '全州');
      expect(p.birthDateSolar, '1957-05-07');
      expect(p.spouseBirth, '甲午 1954년 陰3월 2일');
    });
    test('붙여 쓴 女○○夫○○○', () {
      final p = one('女貞淑夫金大韓');
      expect((p.nameHanja, p.spouseHanja), ('貞淑', '金大韓'));
    });
    test('夫가 없으면 기존처럼 사위 이름으로 읽는다', () {
      final p = one('女權大運 安東人');
      expect((p.nameHanja, p.spouseHanja, p.spouseBongwan), ('', '權大運', '安東'));
    });
    test('士大夫·夫人은 남편 표지가 아니다', () {
      expect(one('女權大運 父通政大夫 金海人').nameHanja, '');
      expect(one('女權大運 貞夫人 金氏').nameHanja, '');
    });
  });

  test('음력으로 적었거나 구분이 없는 서기 날짜는 양력 값으로 쓰지 않는다', () {
    final p = one('子遠 生 癸酉 1933년 陰6월17일 卒 庚辰 2000년 陽12월10일');
    expect(p.birthDateSolar, isNull);
    expect(p.birthDateLunar, '癸酉 1933년 陰6월 17일');
    expect(p.deathDateSolar, '2000-12-10');
  });

  test('간체자로 읽힌 원문은 파싱만 되돌리고 원문은 그대로 둔다', () {
    final p = one('子显遠 号德显 己已十月初七日生');
    expect(p.nameHanja, '顯遠');
    expect(p.ho, '德顯');
    expect(p.birthDateLunar, contains('己巳'));
    expect(p.rawText, contains('显遠'));
    const printed = '尙豊峯巖勛征据党没后干';
    expect(OcrTextNormalizer.restoreForms(printed), printed);
  });

  test('재혼·무후·미판독·좌향 오류를 확인 사유로 알린다', () {
    expect(kinds(one('子遠 无后')), contains('no_heir'));
    expect(kinds(one('子遠 配光山金氏 繼配原州元氏')), contains('remarriage'));
    expect(kinds(one('子遠 墓□山')), contains('unread_glyph'));
    expect(kinds(one('子遠 墓谷里壬坐卯向')), contains('orientation'));
    expect(kinds(one('子遠 墓谷里壬坐丙向')), isNot(contains('orientation')));
  });

  test('이름을 적지 않은 딸에게 이름 입력을 요구하지 않는다', () {
    final daughter = one('女權大運');
    expect(buildPersonTasks([daughter]).map((t) => t.kind),
        isNot(contains(PersonTaskKind.missingName)));
  });

  test('충돌이 남은 합치기는 검수 완료를 유지하지 않고 출처를 남긴다', () {
    final r = mergePersons(
      keep: Person(id: 'a', nameHanja: '遠', sega: 3, reviewStatus: Person.reviewReviewed),
      remove: Person(id: 'b', nameHanja: '遠', sega: 4,
          sourceDocumentPath: 'b.pdf', sourcePageNumber: 7),
      all: const []);
    expect(r.merged.reviewStatus, Person.reviewUncertain);
    expect(r.merged.sourcePageNumber, 7);
  });
}
