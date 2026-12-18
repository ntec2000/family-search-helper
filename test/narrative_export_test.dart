import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/services/narrative_export.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HanjaDict.instance.load());

  List<Person> family() {
    final father = Person(id: 'f', nameHanja: '昃', nameHangul: '측', surnameHanja: '李',
        surnameHangul: '이', gender: 'M', sega: 20, birthDateLunar: '丁未生',
        relation: '넷째 아들', spouseHanja: '原州邊氏', spouseFather: '國聖',
        spouseGrandfather: '同知', spouseMaternalGrandfather: '文化柳承春',
        spouseBirth: '壬戌生', rawText: '子昃');
    final son1 = Person(id: 's1', nameHanja: '格', nameHangul: '격', surnameHangul: '이',
        gender: 'M', sega: 21, birthDateLunar: '壬辰生', fatherId: 'f', rawText: '子格');
    final son2 = Person(id: 's2', nameHanja: '核', nameHangul: '핵', surnameHangul: '이',
        gender: 'M', sega: 21, fatherId: 'f', burialPlace: '白石面 鶴洞', rawText: '子核');
    final daughter = Person(id: 'd1', gender: 'F', surnameHangul: '이', sega: 21,
        fatherId: 'f', spouseHanja: '權頭', rawText: '女權頭');
    final grandson = Person(id: 'g', nameHanja: '炳吉', nameHangul: '병길', surnameHangul: '이',
        gender: 'M', sega: 22, fatherId: 's1', rawText: '子炳吉 二卷三九三');
    father.childrenIds.addAll(['s1', 's2', 'd1']);
    son1.childrenIds.add('g');
    return [father, son1, son2, daughter, grandson];
  }

  test('본인 → 아내 → 처가 → 자녀 순서와 기록 순서 서수를 쓴다', () {
    final text = NarrativeExport.build(family());
    final order = ['이름: 이측(昃)', '이측의 아내 이름:', '이측의 처가 가족 정보',
      '이측의 첫째 아들 이름: 이격(格)', '이측의 둘째 아들 이름: 이핵(核)',
      '이측의 첫째 딸 이름:', '이격의 첫째 아들 이름: 이병길(炳吉)'];
    var at = -1;
    for (final item in order) {
      final next = text.indexOf(item);
      expect(next, greaterThan(at), reason: item);
      at = next;
    }
    expect(text, contains('넷째 아들'));
    expect(text, contains('매장지: 白石面 鶴洞'));
    expect(text, contains('기록 순서이며 출생 순서를 확정한 것이 아닙니다'));
  });

  test('처가 이름은 아내 성씨를 붙인 후보, 외조부는 기록 그대로 쓴다', () {
    final text = NarrativeExport.build(family());
    expect(text, contains('처의 아버지(장인) 이름: 변국성(邊國聖) / 부인이름: 변국성(邊國聖)의 부인'));
    expect(text, contains('할아버지(장인의 아버지) 이름: 변동지(邊同知)'));
    expect(text, contains('처의 외할아버지 이름: 文化柳承春'));
    expect(text, contains('출생 · 사망: 壬戌生 (풀이: 임술년 출생) · 사망 정보 미상'));
  });

  test('이름 없는 딸에게 이름을 만들지 않고 남편만 적는다', () {
    final text = NarrativeExport.build(family());
    expect(text, contains('이측의 첫째 딸 이름: 이씨 (이름 미기재)'));
    expect(text, contains('이씨의 남편 이름: 권두(權頭)'));
    expect(text, contains('남편 가족 정보: 기록 없음'));
  });

  test('다른 페이지 표기는 근거와 함께 보여 주고, 없는 정보는 미상으로 둔다', () {
    final text = NarrativeExport.build(family());
    expect(text, contains('다른 페이지 이어짐 표기: 二卷三九三'));
    final son2 = text.substring(text.indexOf('이측의 둘째 아들'));
    expect(son2.split('\n')[1], '출생 · 사망: 정보 미상');
  });

  test('부모를 연결하지 않은 인물은 관계를 추측하지 않고 따로 적는다', () {
    final people = family()..add(Person(id: 'x', nameHanja: '炳直', nameHangul: '병직',
        surnameHangul: '이', gender: 'M', sega: 22, rawText: '子炳直'));
    final text = NarrativeExport.build(people);
    expect(text, contains('이름: 이병직(炳直)'));
    expect(text, isNot(contains('의 둘째 아들 이름: 이병직')));
  });

  test('배우자 기록이 없으면 아내 항목을 만들지 않는다', () {
    final text = NarrativeExport.build([Person(id: 'a', nameHanja: '格', gender: 'M')]);
    expect(text, isNot(contains('아내 이름')));
  });
}
