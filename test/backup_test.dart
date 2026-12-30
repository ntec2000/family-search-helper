import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/screens/backup_screen.dart';
import 'package:family_search_helper/screens/home_screen.dart';
import 'package:family_search_helper/services/backup_db.dart';
import 'package:family_search_helper/services/backup_file.dart';
import 'package:family_search_helper/services/db_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final service = DbService.instance;
  late Directory directory;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    directory = await Directory.systemTemp.createTemp('jokbo-backup-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (call) async => directory.path);
    await service.open();
  });
  tearDownAll(() async {
    await service.close();
    await directory.delete(recursive: true);
  });
  setUp(() async {
    await service.clearAll();
    await service.discardUndo();
    await service.db.delete('app_config');
  });

  Future<List<String>> ids() async =>
      [for (final p in await service.listPersons(creationOrder: true)) p.id];

  test('기록·관계·원문·원본 사진을 백업하고 그대로 복원한다', () async {
    final image = File('${directory.path}/page.png')..writeAsBytesSync([1, 2, 3]);
    final father = Person(id: 'f', gender: 'M', nameHanja: '昃', nameHangul: '측',
        childrenIds: ['c'], sourceImagePath: image.path, rawText: '子昃 원문',
        reviewFlags: ['이름 확인'], reviewStatus: Person.reviewReviewed,
        reviewedAt: DateTime(2026, 12, 1), sega: 21);
    final child = Person(id: 'c', fatherId: 'f', sourceImagePath: image.path,
        sourceDocumentPath: '${directory.path}/gone.pdf');
    await service.upsertPersonsAtomically([father, child], sourceOcrText: 'OCR 원문');
    await service.setConfig('fs_client_id', '비밀');

    final made = await BackupFile.create(
        await service.listPersons(creationOrder: true), await service.backupConfig());
    expect((made.files, made.missing), (1, 1));
    final text = utf8.decode(
        ZipDecoder().decodeBytes(made.bytes).findFile('data.json')!.content);
    expect(text, isNot(contains('비밀')));

    await service.clearAll();
    await service.db.delete('app_config');
    final backup = BackupFile.read(made.bytes);
    expect((backup.personCount, backup.fileCount, backup.missingFiles), (2, 1, 1));
    final people = await backup.materialize();
    expect(await service.applyRestore(people, backup.config, replace: true), 2);

    final restored = (await service.getPerson('f'))!;
    expect(File(restored.sourceImagePath!).readAsBytesSync(), [1, 2, 3]);
    expect(restored.sourceImagePath, isNot(image.path));
    expect(restored.toMap()..remove('source_image_path'),
        father.toMap()..remove('source_image_path'));
    final restoredChild = (await service.getPerson('c'))!;
    expect(restoredChild.fatherId, 'f');
    expect(restoredChild.sourceImagePath, restored.sourceImagePath);
    expect(restoredChild.sourceDocumentPath, isNull);
    expect(await service.getConfig('ocr_source:f'), 'OCR 원문');
  });

  test('다른 파일이나 손상된 파일은 거부한다', () async {
    final other = Archive()..addFile(ArchiveFile.bytes('data.json', utf8.encode('{}')));
    final made = await BackupFile.create([Person(id: 'a')], const {});
    for (final bytes in [
      Uint8List.fromList([1, 2, 3]),
      Uint8List.fromList(ZipEncoder().encode(other)),
      Uint8List.sublistView(made.bytes, 0, made.bytes.length ~/ 2),
    ]) {
      expect(() => BackupFile.read(bytes), throwsFormatException);
    }
  });

  test('더하기는 이미 있는 인물과 그 부가 자료를 바꾸지 않는다', () async {
    await service.upsertPerson(Person(id: 'a', note: '지금 기록'));
    await service.setConfig('fs_person_id_a', 'AAAA-111');
    final saved = await service.applyRestore(
        [Person(id: 'a', note: '백업'), Person(id: 'b')],
        {'ocr_source:a': '백업 원문', 'fs_person_id_b': 'AAAA-111',
          'fs_client_id': '넣으면 안 됨'},
        replace: false);
    expect(saved, 1);
    expect((await service.getPerson('a'))!.note, '지금 기록');
    expect(await service.getConfig('ocr_source:a'), isNull);
    expect(await service.getConfig('fs_person_id_b'), isNull);
    expect(await service.getConfig('fs_client_id'), isNull);
    await service.undoLast();
    expect(await ids(), ['a']);
  });

  test('전체 삭제를 되돌리면 그 뒤 추가한 인물도 남는다', () async {
    final before = Person(id: 'a', rawText: '원문', sega: 3);
    await service.upsertPerson(before);
    await service.clearAllWithUndo();
    expect(await ids(), isEmpty);
    await service.clearAllWithUndo(); // 빈 상태에서 다시 눌러도 보관본을 지킨다.
    expect((await service.undoInfo())!.count, 1);
    await service.upsertPerson(Person(id: 'later'));
    await service.undoLast();
    expect((await ids()).toSet(), {'a', 'later'});
    expect((await service.getPerson('a'))!.toMap(), before.toMap());
    expect(await service.undoInfo(), isNull);
  });

  test('바꾸기 복원은 되돌리고 다시 돌아올 수 있다', () async {
    await service.upsertPerson(Person(id: 'old'));
    await service.setConfig('ocr_source:old', '이전 원문');
    await service.applyRestore([Person(id: 'new')], {'ocr_source:new': '새 원문'},
        replace: true);
    expect(await ids(), ['new']);
    expect(await service.getConfig('ocr_source:old'), isNull);
    await service.undoLast();
    expect(await ids(), ['old']);
    expect(await service.getConfig('ocr_source:old'), '이전 원문');
    await service.undoLast();
    expect(await ids(), ['new']);
    expect(await service.getConfig('ocr_source:new'), '새 원문');
  });

  test('복원 중 실패하면 기존 기록과 되돌리기 자료가 그대로다', () async {
    await service.upsertPerson(Person(id: 'old'));
    await service.db.execute("CREATE TRIGGER fail_new BEFORE INSERT ON persons "
        "WHEN NEW.id = 'bad' BEGIN SELECT RAISE(ABORT, 'x'); END");
    await expectLater(
        service.applyRestore([Person(id: 'ok'), Person(id: 'bad')], const {},
            replace: true),
        throwsA(anything));
    await service.db.execute('DROP TRIGGER fail_new');
    expect(await ids(), ['old']);
    expect(await service.undoInfo(), isNull);
  });

  testWidgets('홈에서 지운 기록을 되돌리고 백업 화면에서 완전히 지운다', (tester) async {
    Future<void> settle() async {
      // 실제 파일 작업이 끝나 진행 표시가 사라질 때까지 기다린다. 정해진 시간만
      // 기다리면 느린 컴퓨터에서 진행 표시가 남아 pumpAndSettle이 끝나지 않는다.
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
        if (i > 0 && find.byWidgetPredicate((widget) => widget is ProgressIndicator)
            .evaluate().isEmpty) {
          break;
        }
      }
      await tester.pumpAndSettle();
    }

    await tester.runAsync(() async {
      await service.upsertPerson(Person(id: 'a', nameHangul: '최해두'));
      await service.clearAllWithUndo();
    });
    await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: HomeScreen())));
    await settle();
    await tester.tap(find.text('지운 기록 1명 되돌리기'));
    await settle();
    expect(find.text('지운 기록 1명 되돌리기'), findsNothing);
    expect(await tester.runAsync(ids), ['a']);

    await tester.runAsync(service.clearAllWithUndo);
    await tester.pumpWidget(const MaterialApp(home: BackupScreen()));
    await settle();
    await tester.ensureVisible(find.text('되돌리기 자료 완전히 지우기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('되돌리기 자료 완전히 지우기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('완전히 지우기'));
    await tester.pump();
    await settle();
    expect(find.text('되돌리기 자료를 지웠습니다.'), findsOneWidget);
    expect(await tester.runAsync(service.undoInfo), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
