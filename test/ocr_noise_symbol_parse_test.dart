import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HanjaDict.instance.load());

  test('구획선을 읽은 기호가 붙어도 딸·사위 후보를 놓치지 않고 원문은 보존한다', () {
    final persons = JokboParser.parseRegions(['女權頭_', '女金免傑_ 金海人', '『子炳直=生'],
        clanHanjaOverride: '李', clanHangulOverride: '이');
    expect(persons.where((p) => p.gender == 'F').map((p) => p.spouseHanja),
        ['權頭', '金免傑']);
    expect(persons.where((p) => p.gender == 'F').every((p) => p.nameHanja.isEmpty), isTrue);
    expect(persons.map((p) => p.rawText), contains('女權頭_'));
    expect(persons.where((p) => p.gender == 'M').map((p) => p.nameHanja), ['炳直']);
  });

  test('기호 제거가 이름 글자를 만들거나 합치지 않는다', () {
    final persons = JokboParser.parseRegions(['子格=核'],
        clanHanjaOverride: '李', clanHangulOverride: '이');
    expect(persons.map((p) => p.nameHanja), isNot(contains('格核')));
  });
}
