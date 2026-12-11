import 'dart:convert';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import '../engine/master_list_import.dart';
import '../models/receiver_database.dart';

/// Persistent local SQLite storage for Ahmed's personal Master List (القائمة الأساسية).
class MasterListRepository {
  static Database? _db;

  static const List<String> _v2Columns = [
    'is_radio INTEGER NOT NULL DEFAULT 0',
    'sat_name TEXT',
    'sat_pos REAL',
    'details TEXT',
  ];

  static Future<Database> _getDb() async {
    if (_db != null) return _db!;
    final dir = await getApplicationDocumentsDirectory();
    final path = '${dir.path}/master_list_v1.db';
    _db = await openDatabase(
      path,
      version: 2,
      // v2: kind, satellite and PIDs, so the list can be put into a file.
      onUpgrade: (db, from, to) async {
        if (from < 2) {
          for (final c in _v2Columns) {
            await db.execute('ALTER TABLE master_channels ADD COLUMN $c');
          }
        }
      },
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
            category TEXT NOT NULL DEFAULT 'عام',
            ${_v2Columns.join(',\n            ')}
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
      final name = r['custom_name'] as String;
      final radio = (r['is_radio'] as num?)?.toInt() == 1;
      NewChannelSpec? details;
      try {
        final d = r['details'] as String?;
        if (d != null) details = MasterListImport.detailsFromJson(jsonDecode(d), name: name, isRadio: radio);
      } catch (_) {}
      return MasterListEntry(
        targetOrder: (r['target_order'] as num).toInt(),
        customName: r['custom_name'] as String,
        frequencyMhz: (r['frequency_mhz'] as num).toInt(),
        polarity: (r['polarity'] as String) == 'V' ? Polarity.vertical : Polarity.horizontal,
        symbolRate: (r['symbol_rate'] as num).toInt(),
        sid: (r['sid'] as num?)?.toInt(),
        category: (r['category'] as String?) ?? 'عام',
        isRadio: radio,
        satelliteName: r['sat_name'] as String?,
        satellitePosition: (r['sat_pos'] as num?)?.toDouble(),
        details: details,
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
          'is_radio': e.isRadio ? 1 : 0,
          'sat_name': e.satelliteName,
          'sat_pos': e.satellitePosition,
          'details': e.details == null ? null : jsonEncode(MasterListImport.detailsToJson(e.details!)),
        });
      }
      await batch.commit(noResult: true);
    });
  }

  /// The open file's channels (TV, then radio) become the Master List, with
  /// each channel's satellite and PIDs ([plugin] describes its records).
  static Future<int> importFromReceiverDatabase(ReceiverDatabase sourceDb, {Object? plugin}) async {
    final entries = MasterListImport.entriesFrom(sourceDb, plugin: plugin);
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
              if (e.isRadio) 'radio': true,
              if (e.satelliteName != null) 'sat': e.satelliteName,
              if (e.satellitePosition != null) 'pos': e.satellitePosition,
              if (e.details != null) 'details': MasterListImport.detailsToJson(e.details!),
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
