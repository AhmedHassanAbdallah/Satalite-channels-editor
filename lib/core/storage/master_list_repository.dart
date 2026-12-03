import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../models/receiver_database.dart';

/// Persistent local SQLite storage for Ahmed's personal Master List (القائمة الأساسية).
class MasterListRepository {
  static Database? _db;

  static Future<Database> _getDb() async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/master_list_v1.db';
    _db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE master_channels (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            target_order INTEGER NOT NULL,
            custom_name TEXT NOT NULL,
            frequency_mhz INTEGER NOT NULL,
            polarity TEXT NOT NULL,
            symbol_rate INTEGER NOT NULL,
            sid INTEGER,
            category TEXT NOT NULL DEFAULT 'عام'
          )
        ''');
        await db.execute('''
          CREATE TABLE sync_meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
      },
    );
    return _db!;
  }

  static Future<List<MasterListEntry>> loadAll() async {
    final db = await _getDb();
    final rows = await db.query('master_channels', orderBy: 'target_order ASC');
    return rows.map((r) {
      return MasterListEntry(
        targetOrder: (r['target_order'] as num).toInt(),
        customName: r['custom_name'] as String,
        frequencyMhz: (r['frequency_mhz'] as num).toInt(),
        polarity: (r['polarity'] as String) == 'V'
            ? Polarity.vertical
            : Polarity.horizontal,
        symbolRate: (r['symbol_rate'] as num).toInt(),
        sid: (r['sid'] as num?)?.toInt(),
        category: (r['category'] as String?) ?? 'عام',
      );
    }).toList();
  }

  /// Replaces the entire Master List atomically (e.g., after reordering or importing).
  static Future<void> saveAll(List<MasterListEntry> entries) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      await txn.delete('master_channels');
      final batch = txn.batch();
      for (int i = 0; i < entries.length; i++) {
        final e = entries[i];
        batch.insert('master_channels', {
          'target_order': i + 1,
          'custom_name': e.customName,
          'frequency_mhz': e.frequencyMhz,
          'polarity': e.polarity == Polarity.vertical ? 'V' : 'H',
          'symbol_rate': e.symbolRate,
          'sid': e.sid,
          'category': e.category,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  /// Builds a Master List directly from any already-sorted ReceiverDatabase!
  static Future<int> importFromReceiverDatabase(ReceiverDatabase sourceDb) async {
    final entries = <MasterListEntry>[];
    for (int i = 0; i < sourceDb.tvChannels.length; i++) {
      final ch = sourceDb.tvChannels[i];
      final tp = sourceDb.findTransponder(ch.tpId);
      if (tp == null) continue;
      entries.add(
        MasterListEntry(
          targetOrder: i + 1,
          customName: ch.name,
          frequencyMhz: tp.frequencyMhz,
          polarity: tp.polarity,
          symbolRate: tp.symbolRate,
          sid: ch.sid,
        ),
      );
    }
    await saveAll(entries);
    return entries.length;
  }

  static Future<String> exportAsJson() async {
    final entries = await loadAll();
    final list = entries
        .map((e) => {
              'order': e.targetOrder,
              'name': e.customName,
              'freq': e.frequencyMhz,
              'pol': e.polarity == Polarity.vertical ? 'V' : 'H',
              'sr': e.symbolRate,
              'sid': e.sid,
              'category': e.category,
            })
        .toList();
    return const JsonEncoder.withIndent('  ').convert({
      'version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'channels': list,
    });
  }

  static Future<void> setLastSyncTime(String isoTime) async {
    final db = await _getDb();
    await db.insert(
      'sync_meta',
      {'key': 'last_sync', 'value': isoTime},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<String?> getLastSyncTime() async {
    final db = await _getDb();
    final rows = await db.query('sync_meta', where: 'key = ?', whereArgs: ['last_sync']);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }
}
