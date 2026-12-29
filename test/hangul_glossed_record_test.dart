import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';

/// 한글 풀이와 한자를 함께 적는 족보. 이름과 기록은 지어낸 예시다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HanjaDict.instance.load());

  test('한글(漢字)로 두 번 적은 기록에서 배우자와 졸년을 읽는다', () {
    const raw = '子明遠 벼슬은 참의(參議)를 지내시다 卒임진(壬辰)년 享年60세 '
        '墓매동(梅洞) 配이씨(李氏)';
    final p = JokboParser.parse(raw).single;
    expect(p.nameHanja, '明遠');
    expect(p.spouseHanja, '李氏');
    expect(p.deathDateLunar, '壬辰年 卒');
    expect(p.burialPlace, '梅洞');
    expect(p.rawText, contains('임진(壬辰)'));
  });

  test('두음법칙으로 달라진 음도 같은 말로 본다', () {
    expect(JokboParser.parse('子明遠 配양씨(梁氏)').single.spouseHanja, '梁氏');
    expect(JokboParser.parse('子明遠 配노씨(魯氏)').single.spouseHanja, '魯氏');
  });

  test('한글에서 못 읽은 칸이 있어도 한자로 배우자를 읽는다', () {
    expect(JokboParser.parse('子明遠 配이□(李氏)').single.spouseHanja, '李氏');
    expect(JokboParser.parse('子明遠 配□□(李氏)').single.spouseHanja, isNull);
  });

  test('음이 다른 괄호와 표지에서 먼 간지는 옮기지 않는다', () {
    expect(JokboParser.parse('子明遠 配고씨(李氏)').single.spouseHanja, isNull);
    expect(JokboParser.parse('子明遠 문과 갑오(甲午)년에 오르다').single.deathDateLunar, isNull);
    expect(JokboParser.parse('子明遠 卒갑축(甲丑)년').single.deathDateLunar, isNull);
  });

  test('왕력이 앞에 붙은 졸년도 간지만 옮긴다', () {
    expect(JokboParser.parse('子明遠 卒당나라 경복(景福)계축(癸丑)년3월1일').single.deathDateLunar,
        '癸丑年 卒');
  });
}
