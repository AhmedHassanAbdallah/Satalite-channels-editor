import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

/// Runs [body] on a temporary copy of the SQLite file [bytes]. With
/// [write], returns the file bytes after [body] (the copy is closed first so
/// SQLite folds its journal back in); otherwise returns null.
Uint8List? withSqliteBytes(Uint8List bytes, void Function(Database db) body, {bool write = false}) {
  final dir = Directory.systemTemp.createTempSync('satdb');
  final file = File('${dir.path}/work_${Random().nextInt(1 << 30)}.db')..writeAsBytesSync(bytes, flush: true);
  final db = sqlite3.open(file.path);
  try {
    if (write) db.execute('BEGIN');
    body(db);
    if (write) db.execute('COMMIT');
  } catch (_) {
    if (write) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {}
    }
    db.dispose();
    dir.deleteSync(recursive: true);
    rethrow;
  }
  db.dispose();
  final out = write ? file.readAsBytesSync() : null;
  try {
    dir.deleteSync(recursive: true);
  } catch (_) {}
  return out;
}

bool hasSqliteTable(Database db, String name) =>
    db.select("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [name]).isNotEmpty;

bool hasSqliteColumn(Database db, String table, String column) =>
    db.select('PRAGMA table_info($table)').any((r) => r['name'] == column);

bool isSqlite(Uint8List b) {
  const magic = 'SQLite format 3';
  if (b.length < 100) return false;
  for (var i = 0; i < magic.length; i++) {
    if (b[i] != magic.codeUnitAt(i)) return false;
  }
  return b[15] == 0;
}
