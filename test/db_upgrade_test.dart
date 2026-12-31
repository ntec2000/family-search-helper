import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:family_search_helper/models/person.dart';
import 'package:family_search_helper/services/db_service.dart';

/// 두 개발본(main 3.5.0 = DB v8, 작업 브랜치 = v8·v10)이 같은 번호에 서로 다른
/// 컬럼을 썼다. 어느 앱에서 올라와도 기록을 잃지 않고 저장·조회가 되어야 한다.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const source = {'source_document_path', 'source_page_number'};
  const review = {'ocr_name_hanja', 'review_status', 'reviewed_at'};
  // 모든 옛 판에 없던 컬럼.
  const added = {'source_area', 'ocr_candidates'};
  const cases = <(String, int, Set<String>)>[
    ('main 3.0.1', 7, {'review_flags', 'generated_name', ...source, ...review}),
    ('main 3.5.0', 8, {'generated_name', ...source, ...review}),
    ('작업 브랜치 v8', 8, {'review_flags', 'generated_name', ...review}),
    ('작업 브랜치 3.0.6', 10, {'review_flags'}),
  ];
  for (final (label, version, missing) in cases) {
    test('$label (DB v$version) → v12', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final directory = await Directory.systemTemp.createTemp('jokbo-upgrade-');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(paths, (call) async => directory.path);
      final legacy = await openDatabase('${directory.path}/family_search.db',
          version: version, onCreate: (db, _) async {
        final row = Person(id: 'old', nameHanja: '格', rawText: '子格').toMap()
          ..removeWhere((key, _) => missing.contains(key) || added.contains(key));
        await db.execute('CREATE TABLE persons (${row.keys.map((key) =>
            '$key ${switch (key) {
              'id' => 'TEXT PRIMARY KEY',
              'source_page_number' || 'sega' => 'INTEGER',
              _ => 'TEXT',
            }}').join(',')})');
        await db.execute('CREATE TABLE app_config (k TEXT PRIMARY KEY, v TEXT)');
        await db.insert('persons', row);
      });
      await legacy.close();
      final service = DbService.instance;
      await service.open();
      expect(await service.db.getVersion(), 12);
      expect((await service.getPerson('old'))!.rawText, '子格');
      await service.upsertPerson(Person(id: 'new', nameHanja: '核',
          reviewFlags: ['확인'], sourceDocumentPath: 'a.pdf', sourcePageNumber: 3,
          ocrNameHanja: '該', sourceArea: [.1, .2, .3, .4],
          ocrCandidates: {'name_hanja': [['該', '核']]}, reviewStatus: Person.reviewUncertain));
      final saved = (await service.getPerson('new'))!;
      expect(saved.reviewFlags, ['확인']);
      expect(saved.sourcePageNumber, 3);
      expect(saved.ocrNameHanja, '該');
      expect(saved.sourceArea, [.1, .2, .3, .4]);
      expect(saved.ocrCandidates, {'name_hanja': [['該', '核']]});
      expect((await service.getPerson('old'))!.sourceArea, isNull);
      await service.close();
      messenger.setMockMethodCallHandler(paths, null);
      await directory.delete(recursive: true);
    });
  }
}
