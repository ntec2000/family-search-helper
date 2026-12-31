import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/screens/result_screen.dart';
import 'package:family_search_helper/services/hanja_dict.dart';
import 'package:family_search_helper/theme/traditional_theme.dart';

void main() {
  testWidgets('여성이라는 이유만으로 딸 관계를 만들지 않는다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final p = Person(id: 'woman', gender: 'F', surnameHangul: '윤', nameHangul: '영희');
    final daughter = Person(id: 'daughter', gender: 'F', surnameHangul: '이',
        relation: '순서 미상딸');
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
      rawText: '', persons: [p, daughter], imagePath: 'missing-test-image',
    )));
    await tester.pumpAndSettle();
    expect(find.text('여성 (이름: 윤영희)'), findsOneWidget);
    expect(find.text('딸 (이름: 영희)'), findsNothing);
    expect(find.text('순서 미상딸 (이름: 이씨 (개인 이름 미상))'), findsOneWidget);
  });

  testWidgets('새 한자 엔진을 쓰지 못했으면 결과 위에 알린다', (tester) async {
    Widget screen(String? problem) => MaterialApp(home: ResultScreen(
        key: ValueKey(problem), rawText: '子甲順', engineProblem: problem,
        persons: [Person(id: 'a', nameHanja: '甲順', gender: 'M')],
        imagePath: 'missing-test-image'));
    await tester.pumpWidget(screen('model: NOT_IMPLEMENTED'));
    await tester.pumpAndSettle();
    expect(find.textContaining('새 한자 엔진을 쓰지 못해'), findsOneWidget);
    expect(find.textContaining('NOT_IMPLEMENTED'), findsOneWidget);
    await tester.pumpWidget(screen(null));
    await tester.pumpAndSettle();
    expect(find.textContaining('새 한자 엔진을 쓰지 못해'), findsNothing);
  });

  testWidgets('다른 엔진의 판독은 미분류 구획과 나누어 접어 둔다', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
        rawText: '子甲順', unparsedRegions: const ['命來 配慶州李氏'],
        comparisonNames: [Person(id: 'c', nameHanja: '甲川', gender: 'M', rawText: '子甲川')],
        persons: [Person(id: 'a', nameHanja: '甲順', gender: 'M')],
        imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 미분류 구획'));
    await tester.pumpAndSettle();
    expect(find.text('命來 配慶州李氏'), findsOneWidget);
    expect(find.text('비교 OCR 후보 · 甲川'), findsNothing);
    await tester.tap(find.text('다르게 읽은 이름 1건'));
    await tester.pumpAndSettle();
    expect(find.text('비교 OCR 후보 · 甲川'), findsOneWidget);
  });

  testWidgets('읽지 못한 세대 칸이 있으면 빠졌다고 알린다', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
        rawText: '子甲順', unreadRows: const [2, 5],
        persons: [Person(id: 'a', nameHanja: '甲順', gender: 'M')],
        imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    expect(find.textContaining('위에서 2, 5번째 세대 칸은 읽지 못해'), findsOneWidget);
  });

  for (final size in [const Size(360, 740), const Size(740, 360)]) {
  testWidgets('$size 확대 글씨에서도 안내와 인물 목록을 스크롤한다', (tester) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme: TraditionalTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.7)),
        child: child!),
      home: ResultScreen(rawText: '子甲順',
        persons: List.generate(12, (i) => Person(id: '$i', nameHanja: '甲順', gender: 'M')),
        imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('검토 안내 펼치기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('검토 안내 펼치기'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('2. 관계 검토'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2. 관계 검토'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.fling(find.byType(NestedScrollView), const Offset(0, -1200), 1000);
    await tester.pumpAndSettle();
    expect(find.byTooltip('인물 작업 메뉴 · 인물 아님 제외').hitTestable(), findsWidgets);
    expect(find.text('추출 인물').hitTestable(), findsOneWidget);
    expect(find.text('원본 이미지'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  }
  testWidgets('순환 관계가 있는 제외 후보 복원은 연결을 차단하고 경고한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final first = Person(id: 'first', nameHanja: '甲', gender: 'M',
        fatherId: 'second', childrenIds: ['second']);
    final second = Person(id: 'second', nameHanja: '乙', gender: 'M',
        fatherId: 'first', childrenIds: ['first']);
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
        rawText: '甲乙', persons: [first, second], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 아님 · 후보 제외').first);
    await tester.pumpAndSettle();
    expect(find.text('결과 1명'), findsOneWidget);
    await tester.tap(find.byTooltip('제외 복원'));
    await tester.pumpAndSettle();
    expect(find.text('결과 2명'), findsOneWidget);
    expect(find.textContaining('복원 실패'), findsOneWidget);
    expect(find.textContaining('순환 가족관계'), findsOneWidget);
    expect(first.fatherId, 'second');
    expect(second.fatherId, 'first');
    expect(tester.takeException(), isNull);
  });

  testWidgets('노출된 인물 아님 버튼으로 제외·복원하고 원래 후보는 보존한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final father = Person(id: 'p', nameHanja: '昃', gender: 'M', childrenIds: ['c']);
    final child = Person(id: 'c', nameHanja: '格', gender: 'M', fatherId: 'p');
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
        rawText: '子昃 子格', persons: [father, child], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    expect(find.text('결과 2명'), findsOneWidget);
    await tester.tap(find.byTooltip('인물 아님 · 후보 제외').first);
    await tester.pumpAndSettle();
    expect(find.text('결과 1명'), findsOneWidget);
    expect(father.childrenIds, ['c']);
    expect(child.fatherId, 'p');
    await tester.tap(find.byTooltip('제외 복원'));
    await tester.pumpAndSettle();
    expect(find.text('결과 2명'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('인물로 분류하지 못한 구획을 원문 검토 목록으로 표시한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ResultScreen(
      rawText: 'm炳直', persons: [], imagePath: 'missing-test-image',
      unparsedRegions: ['m炳直'],
    )));
    await tester.pumpAndSettle();
    expect(find.text('미분류 구획 1건 확인'), findsOneWidget);
    await tester.tap(find.text('미분류 구획 1건 확인'));
    await tester.pumpAndSettle();
    expect(find.text('인물 미분류 구획 (1건)'), findsOneWidget);
    expect(find.text('m炳直'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('OCR 텍스트는 원본이 아닌 인식 결과로 표시한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ResultScreen(
      rawText: '子格', persons: [], imagePath: 'missing-test-image',
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('한자/한글'));
    await tester.pumpAndSettle();
    expect(find.text('OCR 인식 결과 (원본 대조 필요)'), findsOneWidget);
    expect(find.text('原文 (한자)'), findsNothing);
  });

  testWidgets('OCR 비교 결과는 별도 확인이 필요하다고 안내한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ResultScreen(
      rawText: '子格\n[OCR 비교 결과 · 전체/세로 열]\n子核',
      persons: [], imagePath: 'missing-test-image',
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('한자/한글'));
    await tester.pumpAndSettle();
    expect(find.textContaining('자동으로 인물 목록에 추가되지 않으므로'), findsOneWidget);
    expect(find.textContaining('子格\n[OCR 비교 결과 · 전체/세로 열]\n子核'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('복사한 OCR 문장을 새 인물 후보의 원문으로 보존한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ResultScreen(
      rawText: '子格\n[OCR 비교 결과 · 전체/세로 열]\n子核 字君實',
      persons: [], imagePath: 'missing-test-image', sourcePageNumber: 224,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('한자/한글'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OCR 문장으로 인물 추가'));
    await tester.pumpAndSettle();
    final next = find.widgetWithText(FilledButton, '인물 내용 입력');
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, '확인할 OCR 문장'), '子核 字君平');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(next).onPressed, isNull);
    expect(find.text('화면의 OCR 결과와 정확히 일치하는 문장을 붙여 넣으세요.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '확인할 OCR 문장'), '子核 字君實');
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('인물 내용 수정'), findsOneWidget);
    expect(find.text('인식 원문 (보존)'), findsOneWidget);
    expect(find.text('子核 字君實'), findsOneWidget);
    final reason = tester.widget<TextField>(find.widgetWithText(TextField, '출처 · 확인 근거'));
    expect(reason.controller!.text, contains('사용자가 선택한 OCR 문장'));
    expect(reason.controller!.text, contains('입력 문서 224쪽'));
    expect(reason.controller!.text, contains('원본 대조 필요'));
    await tester.tap(find.text('취소').last);
    await tester.pumpAndSettle();
    expect(find.text('결과 0명'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('미분류 구획에서 인물 추가 시 원문을 수정 화면에 보존한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: ResultScreen(
      rawText: 'm炳直', persons: [], imagePath: 'missing-test-image',
      sourcePageNumber: 224, unparsedRegions: ['m炳直'],
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 미분류 구획'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('인물 추가').last);
    await tester.pumpAndSettle();
    expect(find.text('인물 내용 수정'), findsOneWidget);
    expect(find.text('인식 원문 (보존)'), findsOneWidget);
    expect(find.text('m炳直'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('비교 OCR 이름은 원문과 함께 편집하고 취소하면 목록에 넣지 않는다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
      rawText: '子承烈 辛丑生', persons: const [], imagePath: 'missing-test-image',
      comparisonNames: [Person(id: 'comparison', gender: 'M', nameHanja: '承烈',
          birthDateLunar: '辛丑生', rawText: '子承烈 辛丑生')],
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 미분류 구획'));
    await tester.pumpAndSettle();
    expect(find.text('비교 OCR 후보 · 承烈'), findsOneWidget);
    await tester.tap(find.text('인물 추가').last);
    await tester.pumpAndSettle();
    final name = tester.widget<TextField>(find.widgetWithText(TextField, '한자 이름'));
    expect(name.controller!.text, '承烈');
    final birth = tester.widget<TextField>(
        find.widgetWithText(TextField, '출생 · 간지/음력 원문'));
    expect(birth.controller!.text, isEmpty);
    await tester.tap(find.text('취소').last);
    await tester.pumpAndSettle();
    expect(find.text('결과 0명'), findsOneWidget);
  });

  testWidgets('간지 없는 인물도 같은 기준의 세대 차이로 역산하고 근거를 검토한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final person = Person(id: 'generation-p', gender: 'M', nameHangul: '갑', sega: 7);
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
        rawText: '子甲 七世', persons: [person], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 작업 메뉴 · 인물 아님 제외').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('만세력 출생 연도 추정'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('세대 차이로 출생 연도 추정'));
    await tester.pumpAndSettle();
    Finder field(String label) => find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.labelText == label);
    await tester.enterText(field('기준 인물의 확인된 출생 서기'), '1650');
    await tester.enterText(field('기준 인물의 世 번호'), '10');
    await tester.enterText(field('기준 인물·출처'), '검증용 A 출생 기록');
    await tester.pumpAndSettle();
    expect(find.textContaining('후보: 약 1560년'), findsNothing);
    await tester.ensureVisible(find.text('같은 시조·같은 世 계산 기준임을 확인했습니다'));
    await tester.tap(find.text('같은 시조·같은 世 계산 기준임을 확인했습니다'));
    await tester.pumpAndSettle();
    expect(find.textContaining('후보: 약 1560년 (about 1560)'), findsOneWidget);
    expect(find.textContaining('세대 차이 -3 × 30년'), findsOneWidget);
    await tester.tap(find.text('승인'));
    await tester.pumpAndSettle();
    expect(find.textContaining('서기 about 1560'), findsOneWidget);
    expect(person.birthDateSolar, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('1600년 기준 임진년 출생 후보를 약 1592년으로 검토한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final person = Person(id: 'old-year', gender: 'M', nameHanja: '格',
        surnameHangul: '이', nameHangul: '격', birthDateLunar: '壬辰年 生');
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
        rawText: '子格 壬辰年 生', persons: [person], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 작업 메뉴 · 인물 아님 제외').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('만세력 출생 연도 추정'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '1600');
    await tester.pumpAndSettle();
    expect(find.textContaining('후보: 약 1592년 (about 1592)'), findsOneWidget);
    await tester.tap(find.text('승인'));
    await tester.pumpAndSettle();
    expect(find.textContaining('서기 about 1592'), findsOneWidget);
    expect(person.birthDateSolar, isNull);
    expect(person.birthDateLunar, '壬辰年 生');
    expect(tester.takeException(), isNull);
  });

  testWidgets('사망 간지 연도를 검토해 추정하고 출생 기록은 바꾸지 않는다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final original = Person(id: 'p', nameHanja: '昃', gender: 'M',
      birthDateLunar: '丁未生', deathDateLunar: '庚申八月三日卒');
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
      rawText: '원문', persons: [original], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 작업 메뉴 · 인물 아님 제외').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('만세력 사망 연도 추정'));
    await tester.pumpAndSettle();
    expect(find.text('사망 연도 추정 검토'), findsOneWidget);
    expect(find.textContaining('가능한 간지 연도 (1000~2100):'), findsOneWidget);
    expect(find.textContaining('1920'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '1920');
    await tester.pumpAndSettle();
    expect(find.textContaining('about 1920'), findsOneWidget);
    await tester.tap(find.text('승인'));
    await tester.pumpAndSettle();
    expect(find.textContaining('사망 서기 about 1920'), findsOneWidget);
    expect(original.deathDateSolar, isNull);
    expect(original.birthDateLunar, '丁未生');
    expect(original.deathDateLunar, '庚申八月三日卒');
    expect(tester.takeException(), isNull);
  });

  testWidgets('동일 거리의 두 간지 연도 중 검토자가 직접 선택할 수 있다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final person = Person(id: 'p', nameHanja: '甲順', gender: 'M',
      deathDateLunar: '庚戌卒');
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
      rawText: '원문', persons: [person], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('인물 작업 메뉴 · 인물 아님 제외').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('만세력 사망 연도 추정'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '1880');
    await tester.pumpAndSettle();
    expect(find.textContaining('간지·기준 연도를 확인하세요'), findsOneWidget);
    await tester.tap(find.text('선택하지 않으면 가까운 연도 제안'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1910').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('후보: 약 1910년 (about 1910)'), findsOneWidget);
    await tester.tap(find.text('승인'));
    await tester.pumpAndSettle();
    expect(find.textContaining('사망 서기 about 1910'), findsOneWidget);
    expect(person.deathDateSolar, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('배우자 부친 후보의 한자와 사전 한글 음을 함께 표시한다', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() => HanjaDict.instance.load());
    final p = Person(id: 'p', gender: 'M', nameHanja: '格',
      spouseHanja: '豊壤趙氏', spouseFather: '永復');
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
      rawText: '원문', persons: [p], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('가족 이름 후보 목록'));
    await tester.pumpAndSettle();
    expect(find.textContaining('趙永復(조영복)'), findsWidgets);
    expect(find.textContaining('성씨 추정'), findsOneWidget);
    expect(p.spouseFather, '永復');
    expect(tester.takeException(), isNull);
  });


  testWidgets('검수 상태 표시와 확인 필요 인물만 보기', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final father = Person(id: 'f', nameHanja: '昃', gender: 'M', sega: 20, rawText: '子昃');
    final son = Person(id: 's', nameHanja: '格', gender: 'M', sega: 21, rawText: '子格',
        fatherId: 'f');
    father.childrenIds.add('s');
    final blank = Person(id: 'b', gender: 'M', sega: 21, rawText: '子', fatherId: 'f');
    father.childrenIds.add('b');
    await tester.pumpWidget(MaterialApp(home: ResultScreen(
      rawText: '子昃\n子格\n子', persons: [father, son, blank], imagePath: 'missing-test-image')));
    await tester.pumpAndSettle();
    expect(find.text('검수 완료 0/3명 · 불명확 0/3명 · 확인 필요 1/3명'), findsOneWidget);
    expect(find.textContaining('△ 이름 판독 없음'), findsOneWidget);

    await tester.tap(find.text('확인이 필요한 인물만 보기'));
    await tester.pumpAndSettle();
    expect(find.text('昃 (이름: 昃)'), findsNothing);
    expect(find.textContaining('[21世] (이름 미상)'), findsOneWidget);
    await tester.tap(find.text('확인이 필요한 인물만 보기'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('인물 작업 메뉴 · 인물 아님 제외').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('원본 대조 · 검수 완료로 표시'));
    await tester.pumpAndSettle();
    expect(find.text('검수 완료 1/3명 · 불명확 0/3명 · 확인 필요 1/3명'), findsOneWidget);

    await tester.tap(find.byTooltip('인물 작업 메뉴 · 인물 아님 제외').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('판독 불명확으로 표시'));
    await tester.pumpAndSettle();
    expect(find.text('검수 완료 1/3명 · 불명확 1/3명 · 확인 필요 1/3명'), findsOneWidget);
    expect(find.textContaining('[불명확]'), findsOneWidget);
  });
}
