import 'package:sqflite/sqflite.dart';

/// Helper for Twin 4000 (.db) standard SQLite 3 channel databases.
/// Verified tables:
/// - satellite_table (id, disp_order, name, ...)
/// - satellite_transponder_table (id, sat_id, disp_order, ...)
/// - program_table (id, tp_id, service_id, ...)
/// - fav_name_table / fav_prog_table
class TwinSqliteHelper {
  static Future<List<Map<String, Object?>>> loadPrograms(String dbPath) async {
    final db = await openDatabase(dbPath, readOnly: true);
    try {
      return await db.rawQuery('''
        SELECT p.id, p.service_id, p.tp_id, p.name, p.disp_order
        FROM program_table p
        ORDER BY p.disp_order ASC, p.id ASC
      ''');
    } finally {
      await db.close();
    }
  }

  static Future<void> renameProgram(String dbPath, int id, String newName) async {
    final db = await openDatabase(dbPath);
    try {
      await db.update(
        'program_table',
        {'name': newName},
        where: 'id = ?',
        whereArgs: [id],
      );
    } finally {
      await db.close();
    }
  }

  static Future<void> updateOrder(String dbPath, List<int> orderedIds) async {
    final db = await openDatabase(dbPath);
    try {
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (int i = 0; i < orderedIds.length; i++) {
          batch.update(
            'program_table',
            {'disp_order': i + 1},
            where: 'id = ?',
            whereArgs: [orderedIds[i]],
          );
        }
        await batch.commit(noResult: true);
      });
    } finally {
      await db.close();
    }
  }
}
