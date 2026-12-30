import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/person.dart';
import 'db_service.dart';

/// 마지막 '모든 기록 삭제' 또는 '복원' 직전 상태.
class UndoInfo {
  const UndoInfo(this.kind, this.at, this.count);
  static const clear = 'clear';
  static const restore = 'restore';

  final String kind;
  final DateTime at;
  final int count;
}

/// 전체 삭제·복원과 그 되돌리기. 모두 한 트랜잭션으로 처리한다.
///
/// 직전 상태는 별도 표에 그대로 복사한다. 설정 한 칸에 JSON으로 넣으면
/// Android의 행 크기 제한(약 2MB)을 넘을 수 있다.
extension BackupDb on DbService {
  static const _infoKey = 'records_undo_info';
  static const _mergeUndoKey = 'last_merge_undo';

  /// 백업에 넣는 설정. 로그인·연동 설정은 넣지 않는다.
  static const configPrefixes = [
    'ocr_source:',
    'fs_person_id_',
    'fs_production_person_id_',
    'fs_upload_pending_',
    'fs_production_upload_pending_',
  ];

  static bool isBackupConfig(String key) =>
      configPrefixes.any(key.startsWith);

  static final _configWhere = configPrefixes
      .map((p) => "substr(k, 1, ${p.length}) = '$p'")
      .join(' OR ');

  Future<Map<String, String>> backupConfig() async {
    final rows = await db.query('app_config', where: _configWhere);
    return {
      for (final row in rows) row['k'] as String: (row['v'] as String?) ?? '',
    };
  }

  Future<UndoInfo?> undoInfo() async {
    final raw = await getConfig(_infoKey);
    if (raw == null || raw.isEmpty) return null;
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return UndoInfo(map['kind'] as String,
        DateTime.parse(map['at'] as String), map['count'] as int);
  }

  Future<void> clearAllWithUndo() async {
    await db.transaction((txn) async {
      if (!await _snapshot(txn, UndoInfo.clear)) return;
      await txn.delete('persons');
      await txn.delete('app_config', where: 'k = ?', whereArgs: [_mergeUndoKey]);
    });
  }

  /// [replace]면 지금 기록을 백업 내용으로 바꾸고, 아니면 앱에 없는 인물만 더한다.
  /// 저장한 인물 수를 돌려준다.
  Future<int> applyRestore(List<Person> persons, Map<String, String> config,
      {required bool replace}) async {
    var saved = 0;
    await db.transaction((txn) async {
      await _snapshot(txn, UndoInfo.restore);
      await txn.delete('app_config', where: 'k = ?', whereArgs: [_mergeUndoKey]);
      if (replace) {
        await txn.delete('persons');
        await txn.delete('app_config', where: _configWhere);
      }
      final known = {
        for (final row in await txn.query('persons', columns: ['id']))
          row['id'] as String,
      };
      final skipped = <String>{};
      for (final person in persons) {
        if (!known.add(person.id)) {
          skipped.add(person.id);
          continue;
        }
        await txn.insert('persons', person.toMap());
        saved++;
      }
      final used = {
        for (final row in await txn.query('app_config', where: _configWhere))
          if ((row['k'] as String).contains('person_id_')) row['v'],
      };
      for (final entry in config.entries) {
        if (!isBackupConfig(entry.key)) continue;
        final prefix = configPrefixes.firstWhere(entry.key.startsWith);
        // 지금 기록을 남긴 인물의 부가 자료와 이미 쓰인 외부 ID는 건드리지 않는다.
        if (skipped.contains(entry.key.substring(prefix.length))) continue;
        if (prefix.contains('person_id_') && used.contains(entry.value)) continue;
        await txn.insert('app_config', {'k': entry.key, 'v': entry.value},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
    return saved;
  }

  /// 전체 삭제는 지운 인물을 되살리되 그 뒤 추가한 인물도 남긴다.
  /// 복원은 직전 상태와 맞바꾸므로 한 번 더 누르면 복원한 상태로 돌아간다.
  Future<void> undoLast() async {
    final info = await undoInfo();
    if (info == null) return;
    await db.transaction((txn) async {
      await txn.delete('app_config', where: 'k = ?', whereArgs: [_mergeUndoKey]);
      if (info.kind == UndoInfo.clear) {
        await _copyBack(txn, 'persons_undo', 'app_config_undo');
        await _drop(txn);
        return;
      }
      await txn.execute('DROP TABLE IF EXISTS persons_swap');
      await txn.execute('DROP TABLE IF EXISTS app_config_swap');
      await txn.execute('ALTER TABLE persons_undo RENAME TO persons_swap');
      await txn.execute('ALTER TABLE app_config_undo RENAME TO app_config_swap');
      if (!await _snapshot(txn, UndoInfo.restore)) await _drop(txn);
      await txn.delete('persons');
      await txn.delete('app_config', where: _configWhere);
      await _copyBack(txn, 'persons_swap', 'app_config_swap');
      await txn.execute('DROP TABLE persons_swap');
      await txn.execute('DROP TABLE app_config_swap');
    });
  }

  /// 되돌리기용 자료를 기기에서 완전히 지운다.
  Future<void> discardUndo() => db.transaction(_drop);

  Future<void> _drop(Transaction txn) async {
    await txn.execute('DROP TABLE IF EXISTS persons_undo');
    await txn.execute('DROP TABLE IF EXISTS app_config_undo');
    await txn.delete('app_config', where: 'k = ?', whereArgs: [_infoKey]);
  }

  /// 기록이 없으면 이전 되돌리기 자료를 덮어쓰지 않고 false를 돌려준다.
  Future<bool> _snapshot(Transaction txn, String kind) async {
    final count = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM persons')) ?? 0;
    if (count == 0) return false;
    await _drop(txn);
    await txn.execute(
        'CREATE TABLE persons_undo AS SELECT * FROM persons ORDER BY rowid');
    await txn.execute('CREATE TABLE app_config_undo AS '
        'SELECT * FROM app_config WHERE $_configWhere');
    await txn.insert('app_config', {
      'k': _infoKey,
      'v': jsonEncode({
        'kind': kind,
        'at': DateTime.now().toIso8601String(),
        'count': count,
      }),
    });
    return true;
  }

  Future<void> _copyBack(
      Transaction txn, String persons, String config) async {
    Future<Set<String>> columns(String table) async => {
          for (final row in await txn.rawQuery('PRAGMA table_info($table)'))
            row['name'] as String,
        };
    // 앱이 올라가며 열이 늘었어도 양쪽에 있는 열만 옮긴다.
    final shared = (await columns('persons'))
        .intersection(await columns(persons))
        .join(', ');
    await txn.execute('INSERT OR IGNORE INTO persons ($shared) '
        'SELECT $shared FROM $persons ORDER BY rowid');
    await txn.execute('INSERT OR IGNORE INTO app_config (k, v) '
        'SELECT k, v FROM $config');
  }
}
