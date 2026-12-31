import 'package:path/path.dart' as p;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../models/person.dart';
import 'person_relation_validator.dart';
import 'parent_child_review.dart';
import 'web_database_stub.dart'
    if (dart.library.js_interop) 'web_database.dart';

class DbService {
  DbService._();
  static final DbService instance = DbService._();

  Database? _db;

  Future<void> open() async {
    if (_db != null) return;
    configureWebDatabase();
    final path = kIsWeb ? 'family_search.db' : p.join(
        (await getApplicationDocumentsDirectory()).path, 'family_search.db');
    _db = await openDatabase(
      path,
      version: 12,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE persons (
            id TEXT PRIMARY KEY,
            name_hanja TEXT, name_hangul TEXT, name_roman TEXT, generated_name TEXT,
            surname_hanja TEXT, surname_hangul TEXT,
            ja TEXT, ho TEXT, siho TEXT, bongwan TEXT, pa TEXT, sega INTEGER,
            gender TEXT,
            birth_date_lunar TEXT, birth_date_solar TEXT, birth_place TEXT,
            marriage_date TEXT, marriage_place TEXT,
            spouse_hanja TEXT, spouse_hangul TEXT, spouse_father TEXT,
            spouse_mother TEXT, spouse_bongwan TEXT,
            spouse_grandfather TEXT, spouse_great_grandfather TEXT,
            spouse_maternal_grandfather TEXT, spouse_birth TEXT, spouse_death TEXT,
            death_date_lunar TEXT, death_date_solar TEXT, death_place TEXT,
            burial_place TEXT, burial_orientation TEXT,
            father_id TEXT, mother_id TEXT,
            children_ids TEXT, sons_in_law_ids TEXT, in_laws_ids TEXT,
            children_note TEXT, sons_in_law_note TEXT, in_laws_note TEXT,
            in_laws_spouse_note TEXT, reason_statement TEXT, note TEXT,
            relation TEXT, review_flags TEXT,
            source_image_path TEXT, raw_text TEXT,
            source_document_path TEXT, source_page_number INTEGER,
            ocr_name_hanja TEXT, review_status TEXT, reviewed_at TEXT,
            source_area TEXT, ocr_candidates TEXT,
            created_at TEXT, updated_at TEXT
          )''');
        await db.execute(
            'CREATE INDEX idx_name_hangul ON persons(name_hangul)');
        await db.execute('CREATE INDEX idx_sega ON persons(sega)');
        await db.execute(
            'CREATE TABLE app_config (k TEXT PRIMARY KEY, v TEXT)');
      },
      onUpgrade: (db, oldV, newV) async {
        if (oldV < 12) {
          // 원본 사진에서의 위치와 OCR 후보 글자. 기존 인물은 빈 채로 둔다.
          final schema = await db.rawQuery('PRAGMA table_info(persons)');
          for (final col in const ['source_area', 'ocr_candidates']) {
            if (!schema.any((column) => column['name'] == col)) {
              await db.execute('ALTER TABLE persons ADD COLUMN $col TEXT');
            }
          }
        }
        if (oldV < 11) {
          // 두 갈래 개발본이 같은 버전 8에 서로 다른 컬럼을 넣었다(원본 PDF 위치와
          // 확인 필요 사유). 어느 쪽 앱에서 올라오든 빠진 컬럼만 채운다.
          final schema = await db.rawQuery('PRAGMA table_info(persons)');
          for (final (col, type) in const [
            ('source_document_path', 'TEXT'),
            ('source_page_number', 'INTEGER'),
            ('review_flags', 'TEXT'),
          ]) {
            if (!schema.any((column) => column['name'] == col)) {
              await db.execute('ALTER TABLE persons ADD COLUMN $col $type');
            }
          }
        }
        if (oldV < 10) {
          // 검수 기록 컬럼 — 기존 인물은 '검수 전'으로 남기고 원문을 바꾸지 않는다.
          final schema = await db.rawQuery('PRAGMA table_info(persons)');
          for (final col in const ['ocr_name_hanja', 'review_status', 'reviewed_at']) {
            if (!schema.any((column) => column['name'] == col)) {
              await db.execute('ALTER TABLE persons ADD COLUMN $col TEXT');
            }
          }
        }
        if (oldV < 9) {
          final schema = await db.rawQuery('PRAGMA table_info(persons)');
          if (!schema.any((column) => column['name'] == 'generated_name')) {
            await db.execute('ALTER TABLE persons ADD COLUMN generated_name TEXT');
          }
        }
        if (oldV < 2) {
          await db.execute(
              'CREATE TABLE IF NOT EXISTS app_config (k TEXT PRIMARY KEY, v TEXT)');
        }
        if (oldV < 3) {
          // #16 추가 컬럼 — 기존 사용자 데이터 보존하며 안전하게 추가
          for (final col in const [
            'children_note',
            'sons_in_law_note',
            'in_laws_note',
          ]) {
            final schema = await db.rawQuery('PRAGMA table_info(persons)');
            if (!schema.any((column) => column['name'] == col)) {
              await db.execute('ALTER TABLE persons ADD COLUMN $col TEXT');
            }
          }
        }
        if (oldV < 4) {
          // v2.2 추가 컬럼 — 성씨 분리·장모·사돈부인·근거 진술
          for (final col in const [
            'surname_hanja',
            'surname_hangul',
            'spouse_mother',
            'in_laws_spouse_note',
            'reason_statement',
          ]) {
            final schema = await db.rawQuery('PRAGMA table_info(persons)');
            if (!schema.any((column) => column['name'] == col)) {
              await db.execute('ALTER TABLE persons ADD COLUMN $col TEXT');
            }
          }
        }
        if (oldV < 5) {
          // v2.3 추가 컬럼 — 처가(妻家) 계열(장인의 부·증조·아내 외조) + 배우자 생·졸
          for (final col in const [
            'spouse_grandfather',
            'spouse_great_grandfather',
            'spouse_maternal_grandfather',
            'spouse_birth',
            'spouse_death',
          ]) {
            final schema = await db.rawQuery('PRAGMA table_info(persons)');
            if (!schema.any((column) => column['name'] == col)) {
              await db.execute('ALTER TABLE persons ADD COLUMN $col TEXT');
            }
          }
        }
        if (oldV < 6) {
          // v2.4 추가 컬럼 — 특이사항/메모(出系·양자·한글 오기 등)
          final schema = await db.rawQuery('PRAGMA table_info(persons)');
          if (!schema.any((column) => column['name'] == 'note')) {
            await db.execute('ALTER TABLE persons ADD COLUMN note TEXT');
          }
        }
        if (oldV < 7) {
          // v2.6 추가 컬럼 — 아버지와의 가족관계(첫째아들/둘째딸 등)
          final schema = await db.rawQuery('PRAGMA table_info(persons)');
          if (!schema.any((column) => column['name'] == 'relation')) {
            await db.execute('ALTER TABLE persons ADD COLUMN relation TEXT');
          }
        }
      },
    );
  }

  Database get db => _db!;

  /// 연결을 닫는다. 다음 [open]에서 같은 파일을 다시 연다(앱 재실행 확인용).
  Future<void> close() async {
    final current = _db;
    _db = null;
    await current?.close();
  }

  Future<void> upsertPerson(Person p) async {
    await db.insert('persons', p.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 저장 전에 모든 인물의 관계 참조를 확인하고, 오류가 있으면 전체 롤백한다.
  /// 기존 upsertPersonsAtomically는 호환성을 위해 유지한다.
  Future<void> upsertPersonsValidated(Iterable<Person> persons) async {
    final pending = persons.toList(growable: false);
    final ids = pending.map((p) => p.id).toList(growable: false);
    if (ids.any((id) => id.trim().isEmpty) || ids.toSet().length != ids.length) {
      throw StateError('저장 대상에 빈 인물 ID 또는 중복 ID가 있습니다.');
    }
    final issues = ParentChildReview.validateReviewedBatch(pending);
    if (issues.isNotEmpty) throw StateError(issues.join('; '));
    await db.transaction((txn) async {
      final rows = await txn.query('persons', columns: ['id', 'gender']);
      final knownIds = <String>{
        ...rows.map((row) => row['id'] as String),
        ...ids,
      };
      final knownGenders = <String, String>{
        for (final row in rows) row['id'] as String: (row['gender'] as String?) ?? 'U',
        for (final person in pending) person.id: person.gender,
      };
      for (final person in pending) {
        final errors = PersonRelationValidator.validate(
          personId: person.id,
          fatherId: person.fatherId,
          motherId: person.motherId,
          childrenIds: person.childrenIds,
          sonsInLawIds: person.sonsInLawIds,
          inLawsIds: person.inLawsIds,
          knownPersonIds: knownIds,
          knownPersonGenders: knownGenders,
        );
        if (errors.isNotEmpty) {
          throw StateError('인물 ${person.id}: ${errors.join('; ')}');
        }
      }
      for (final person in pending) {
        await txn.insert('persons', person.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> upsertPersonsAtomically(Iterable<Person> persons, {String? sourceOcrText}) async {
    final pending = persons.toList(growable: false);
    final ids = pending.map((p) => p.id).toList(growable: false);
    if (ids.any((id) => id.trim().isEmpty) || ids.toSet().length != ids.length) {
      throw StateError('저장 대상에 빈 인물 ID 또는 중복 ID가 있습니다.');
    }
    final issues = ParentChildReview.validateReviewedBatch(pending);
    if (issues.isNotEmpty) throw StateError(issues.join('; '));
    await db.transaction((txn) async {
      final rows = await txn.query('persons', columns: ['id', 'gender']);
      final knownIds = <String>{
        ...rows.map((row) => row['id'] as String),
        ...ids,
      };
      final knownGenders = <String, String>{
        for (final row in rows) row['id'] as String: (row['gender'] as String?) ?? 'U',
        for (final person in pending) person.id: person.gender,
      };
      for (final person in pending) {
        final errors = PersonRelationValidator.validate(
          personId: person.id,
          fatherId: person.fatherId,
          motherId: person.motherId,
          childrenIds: person.childrenIds,
          sonsInLawIds: person.sonsInLawIds,
          inLawsIds: person.inLawsIds,
          knownPersonIds: knownIds,
          knownPersonGenders: knownGenders,
        );
        if (errors.isNotEmpty) {
          throw StateError('인물 ${person.id}: ${errors.join('; ')}');
        }
      }
      for (final person in pending) {
        await txn.insert('persons', person.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (sourceOcrText != null && pending.isNotEmpty) {
        await txn.insert('app_config', {'k': 'ocr_source:${pending.first.id}', 'v': sourceOcrText},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<List<Person>> listPersons({String? search, bool creationOrder = false}) async {
    // 텍스트 내보내기는 생성 순서를 사용한다. 같은 시각이면 저장 순서를 보존한다.
    // 이는 인물의 출생순서나 가족관계를 뜻하지 않는다.
    final order = creationOrder ? 'created_at ASC, rowid ASC' : 'updated_at DESC';
    final rows = search == null || search.isEmpty
        ? await db.query('persons', orderBy: order)
        : await db.query('persons',
            where: 'name_hangul LIKE ? OR name_hanja LIKE ? OR generated_name LIKE ?',
            whereArgs: ['%$search%', '%$search%', '%$search%'],
            orderBy: order);
    return rows.map(Person.fromMap).toList();
  }

  Future<Person?> getPerson(String id) async {
    final rows = await db.query('persons', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return Person.fromMap(rows.first);
  }

  Future<void> deletePerson(String id) async {
    await db.delete('persons', where: 'id = ?', whereArgs: [id]);
  }

  /// v2.6 — 등록된 인물 전체 삭제 (새로고침/초기화 시 사용)
  Future<void> clearAll() async {
    await db.delete('persons');
  }

  Future<int> count() async {
    final r = await db.rawQuery('SELECT COUNT(*) AS c FROM persons');
    return Sqflite.firstIntValue(r) ?? 0;
  }

  // ─── 앱 설정 (키-값) ──────────────────────────────────────
  Future<String?> getConfig(String key) async {
    final rows =
        await db.query('app_config', where: 'k = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['v'] as String?;
  }

  Future<void> setConfig(String key, String value) async {
    await db.insert('app_config', {'k': key, 'v': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 확인된 ID 연결을 중복·대기 상태 검사와 함께 원자적으로 저장한다.
  Future<void> bindConfirmedFamilySearchId({required String personId,
      required String targetId, required bool sandbox}) async {
    final target = targetId.trim().toUpperCase();
    if (personId.trim().isEmpty || !RegExp(r'^[A-Z0-9-]{4,40}$').hasMatch(target)) {
      throw StateError('인물 ID를 확인하세요.');
    }
    final prefix = sandbox ? 'fs_person_id_' : 'fs_production_person_id_';
    final pendingPrefix = sandbox ? 'fs_upload_pending_' : 'fs_production_upload_pending_';
    final key = '$prefix$personId';
    await db.transaction((txn) async {
      final people = await txn.query('persons', columns: ['id'],
          where: 'id = ?', whereArgs: [personId], limit: 1);
      if (people.isEmpty) throw StateError('앱 인물을 찾을 수 없습니다.');
      final pending = await txn.query('app_config', columns: ['v'],
          where: 'k = ?', whereArgs: ['$pendingPrefix$personId'], limit: 1);
      if (pending.isNotEmpty && pending.first['v'] == '1') {
        throw StateError('미확인 등록 기록을 먼저 확인하세요.');
      }
      final bindings = await txn.query('app_config', columns: ['k', 'v'],
          where: 'substr(k, 1, ?) = ?', whereArgs: [prefix.length, prefix]);
      for (final row in bindings) {
        final existing = (row['v'] as String? ?? '').trim().toUpperCase();
        if (row['k'] == key && existing.isNotEmpty && existing != target) {
          throw StateError('다른 FamilySearch ID가 이미 연결되어 있습니다.');
        }
        if (row['k'] != key && existing == target) {
          throw StateError('이 ID가 다른 앱 인물에 이미 연결되어 있습니다.');
        }
      }
      await txn.insert('app_config', {'k': key, 'v': target},
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }
}
