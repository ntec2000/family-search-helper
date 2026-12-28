import 'package:sqflite/sqflite.dart';

import '../models/person.dart';
import 'db_service.dart';

/// v3.5 — 중복 합치기 저장·되돌리기 (트랜잭션으로 한 번에 처리).
extension PersonMergeDb on DbService {
  /// 합쳐진 인물 저장, 지워질 기록 삭제, 관계가 옮겨진 인물 저장을
  /// 한 트랜잭션으로 실행한다. 중간에 실패하면 전부 되돌아간다.
  Future<void> applyMerge({
    required Person merged,
    required String removeId,
    required List<Person> updatedOthers,
  }) async {
    await db.transaction((txn) async {
      await txn.insert('persons', merged.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace);
      for (final other in updatedOthers) {
        await txn.insert('persons', other.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await txn.delete('persons', where: 'id = ?', whereArgs: [removeId]);
    });
  }

  /// 합치기 전 상태로 되돌린다(합치기 전에 저장해 둔 인물들 복원).
  Future<void> restorePersons(List<Person> persons) async {
    await db.transaction((txn) async {
      for (final person in persons) {
        await txn.insert('persons', person.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }
}
