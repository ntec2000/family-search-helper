import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/models/source_evidence.dart';
import 'package:family_search_helper/services/jokbo_parser.dart';
import 'package:family_search_helper/services/ocr_column_text.dart';
import 'package:family_search_helper/services/ocr_regions.dart';
import 'package:family_search_helper/services/ocr_service.dart';
import 'package:family_search_helper/widgets/candidate_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const evidence = SourceEvidence(area: [.1, .2, .3, .4], readings: [
    [['子'], ['希', '稀'], ['仁', '仨']],
  ]);

  test('이름 글자마다 같은 자리의 후보를 찾고 □도 맞춘다', () {
    expect(evidence.candidatesFor('希仁'), [['希', '稀'], ['仁', '仨']]);
    expect(evidence.candidatesFor('希□'), [['希', '稀'], ['仁', '仨']]);
    expect(evidence.candidatesFor('明仁'), isEmpty);
    // 모두 불명이면 표시와 이름만 있는 짧은 판독의 끝 글자를 쓴다.
    expect(evidence.candidatesFor('□'), [['仁', '仨']]);
    expect(SourceEvidence(readings: [[for (final c in '子格字君平生'.split('')) [c]]])
        .candidatesFor('□'), isEmpty);
    expect(evidence.candidatesFor(''), isEmpty);
  });

  test('일부만 자른 사진의 자리를 원본 사진의 자리로 옮긴다', () {
    final area = SourceEvidence.within([.5, 0, 1, .5], [.2, .4, .4, .8]);
    for (final (at, value) in [.6, .2, .7, .4].indexed) {
      expect(area[at], closeTo(value, 1e-9));
    }
  });

  test('항목마다 어느 열에서 왔는지 돌려준다', () {
    final entries = assembleOcrEntryColumns(['子格', '字君平', '', '子核', '配原州邊氏']);
    expect([for (final entry in entries) entry.columns], [[0, 1], [3, 4]]);
  });

  test('구획 안의 열을 원본 사진의 자리로 옮긴다', () {
    const row = OcrRowArea([.1, .2, .9, .4], null);
    final area = row.columns(.5, .75);
    for (final (at, value) in [.5, .2, .7, .4].indexed) {
      expect(area[at], closeTo(value, 1e-9));
    }
  });

  test('인물 후보에 자리와 글자 후보를 남기고 이름과 기록은 바꾸지 않는다', () {
    final plain = JokboParser.parseRegions(['子希仁 字士安'], clanHanjaOverride: '李');
    final person = JokboParser.parseRegions(['子希仁 字士安'],
        clanHanjaOverride: '李', evidence: [evidence]).single;
    expect(person.nameHanja, plain.single.nameHanja);
    expect(person.ja, plain.single.ja);
    expect(person.sourceArea, [.1, .2, .3, .4]);
    expect(person.ocrCandidates['name_hanja'], [['希', '稀'], ['仁', '仨']]);
    final copy = Person.fromMap(person.toMap());
    expect(copy.sourceArea, person.sourceArea);
    expect(copy.ocrCandidates, person.ocrCandidates);
  });

  test('구획 판독을 쓰지 못하면 다른 문장에 자리를 붙이지 않는다', () {
    final whole = OcrResult(text: '子格', rawBlocks: [], regionTexts: ['子格']);
    expect(OcrService.useSegmentedOrWhole(whole, [], [], evidence: [evidence]).evidence, isNull);
  });

  testWidgets('후보를 눌러 고르거나 불명으로 남기며 원래 판독은 보존한다', (tester) async {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final person = Person(id: 'p', nameHanja: '希仁', ocrNameHanja: '希仁',
        ocrCandidates: {'name_hanja': [['希', '稀'], ['仁', '仨']]});
    Person? edited;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => Scaffold(
      body: TextButton(onPressed: () async => edited = await showDialog<Person>(
          context: context, builder: (_) => CandidateEditor(person: person)),
          child: const Text('수정'))))));
    await tester.tap(find.text('수정'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.textContaining('稀'));
    await tester.tap(find.textContaining('稀'));
    await tester.pump();
    await tester.tap(find.text('□ 불명').last);
    await tester.pump();
    await tester.tap(find.text('내용 적용'));
    await tester.pumpAndSettle();
    expect(edited!.nameHanja, '稀□');
    expect(edited!.ocrNameHanja, '希仁');
    expect(edited!.ocrCandidates, person.ocrCandidates);
  });
}
