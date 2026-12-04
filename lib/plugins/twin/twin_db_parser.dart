import 'dart:typed_data';

import '../../core/models/receiver_database.dart';
import '../sqlite_bytes.dart';

/// Twin (Android-based receivers, `.db`): an SQLite 3 database.
///
/// Read from the real files: `program_table` (name, tv_type '0' TV / '1'
/// radio, disp_order shared by TV and radio, service_id, tp_id),
/// `satellite_transponder_table` (freq, sym_rate, pol '0' = H / '1' = V,
/// sat_id) and `satellite_table` (name, angle in tenths, sat_dir '1' = West).
///
/// Export changes the database only where the user changed something: names
/// (`UPDATE name`), order (the same disp_order values, given out again in
/// the new order) and deleted channels (with their audio, subtitle,
/// favourite and mapping rows). Nothing changed = the original bytes.
class TwinDbParser implements ReceiverFormatPlugin {
  @override
  String get formatId => 'twin_db';

  @override
  String get displayName => 'Twin (.db)';

  @override
  int get maxNameChars => 40;

  @override
  int get maxSatelliteNameChars => 30;

  @override
  bool get satelliteNameAllowsArabic => true;

  @override
  bool canParse(Uint8List bytes) {
    if (!isSqlite(bytes)) return false;
    var ok = false;
    try {
      withSqliteBytes(bytes, (db) {
        ok = hasSqliteTable(db, 'program_table') && hasSqliteTable(db, 'satellite_transponder_table');
      });
    } catch (_) {
      return false;
    }
    return ok;
  }

  static int _int(Object? v) => v is int ? v : int.tryParse('${v ?? ''}') ?? 0;

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final sats = <Satellite>[];
    final tps = <Transponder>[];
    final tv = <Channel>[];
    final radio = <Channel>[];
    withSqliteBytes(bytes, (db) {
      if (hasSqliteTable(db, 'satellite_table')) {
        for (final r in db.select('SELECT * FROM satellite_table ORDER BY disp_order, id')) {
          final angle = _int(r['angle']);
          final west = '${r['sat_dir']}' == '1';
          sats.add(Satellite(
            id: _int(r['id']),
            name: '${r['name'] ?? ''}'.trim(),
            rawBytes: Uint8List(0),
            extraJson: {'name': '${r['name'] ?? ''}'.trim()},
            orbitalPosition: angle > 0 && angle <= 1800 ? (west ? -angle : angle) / 10 : null,
          ));
        }
      }
      for (final r in db.select('SELECT id, sat_id, freq, sym_rate, pol FROM satellite_transponder_table')) {
        final vertical = '${r['pol']}' == '1';
        tps.add(Transponder(
          id: _int(r['id']),
          satId: _int(r['sat_id']),
          frequencyMhz: _int(r['freq']),
          symbolRate: _int(r['sym_rate']),
          polarity: vertical ? Polarity.vertical : Polarity.horizontal,
          flags: vertical ? 1 : 0,
          rawRecord: Uint8List(0),
        ));
      }
      var i = 0;
      for (final r in db.select(
        'SELECT id, tp_id, service_id, name, vid_pid, pcr_pid, pmt_pid, tv_type, disp_order '
        'FROM program_table ORDER BY disp_order, id',
      )) {
        final isRadio = '${r['tv_type']}' == '1';
        final name = '${r['name'] ?? ''}';
        final ch = Channel(
          originalIndex: i++,
          name: name.trim(),
          vpid: _int(r['vid_pid']),
          pcrPid: _int(r['pcr_pid']),
          sid: _int(r['service_id']),
          pmtPid: _int(r['pmt_pid']),
          tpId: _int(r['tp_id']),
          isRadio: isRadio,
          rawRecord: Uint8List(0),
          extraJson: {'id': _int(r['id']), 'name': name.trim(), 'disp': _int(r['disp_order'])},
        );
        (isRadio ? radio : tv).add(ch);
      }
    });
    if (tv.isEmpty && radio.isEmpty) throw const FormatException('ملف توين من غير قنوات.');
    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: 'Twin (.db)',
      sourceFileName: fileName,
      rawFileHeader: Uint8List(0),
      satellites: sats,
      transponders: tps,
      tvChannels: tv,
      radioChannels: radio,
      rawTailSection: Uint8List(0),
      formatMeta: {
        'original': bytes,
        'tvIds': [for (final c in tv) c.extraJson!['id'] as int],
        'radioIds': [for (final c in radio) c.extraJson!['id'] as int],
      },
    );
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final original = db.formatMeta['original'] as Uint8List;
    final renamed = [
      for (final c in db.allChannels)
        if (c.name != c.extraJson!['name']) c,
    ];
    final satRenamed = [
      for (final s in db.satellites)
        if (s.name.trim() != s.extraJson!['name']) s,
    ];
    final keep = {for (final c in db.allChannels) c.extraJson!['id'] as int};
    final allIds = [...db.formatMeta['tvIds'] as List<int>, ...db.formatMeta['radioIds'] as List<int>];
    final deleted = allIds.where((id) => !keep.contains(id)).toList();
    final tvOrder = [for (final c in db.tvChannels) c.extraJson!['id'] as int];
    final radioOrder = [for (final c in db.radioChannels) c.extraJson!['id'] as int];
    bool sameOrder(List<int> now, List<int> before) {
      final kept = before.where(keep.contains).toList();
      if (kept.length != now.length) return false;
      for (var i = 0; i < now.length; i++) {
        if (kept[i] != now[i]) return false;
      }
      return true;
    }

    final tvMoved = !sameOrder(tvOrder, db.formatMeta['tvIds'] as List<int>);
    final radioMoved = !sameOrder(radioOrder, db.formatMeta['radioIds'] as List<int>);
    if (renamed.isEmpty && satRenamed.isEmpty && deleted.isEmpty && !tvMoved && !radioMoved) return original;

    return withSqliteBytes(original, write: true, (sq) {
      for (final c in renamed) {
        sq.execute('UPDATE program_table SET name = ? WHERE id = ?', [c.name, c.extraJson!['id']]);
      }
      for (final s in satRenamed) {
        sq.execute('UPDATE satellite_table SET name = ? WHERE id = ?', [s.name.trim(), s.id]);
      }
      const related = {
        'fav_prog_table': 'prog_id',
        'audio_table': 'prog_id',
        'subtitle_table': 'prog_id',
        'timer_info_table': 'prog_id',
        'sat_program_mapping_table': 'program_id',
      };
      for (final id in deleted) {
        sq.execute('DELETE FROM program_table WHERE id = ?', [id]);
        related.forEach((table, column) {
          if (hasSqliteTable(sq, table) && hasSqliteColumn(sq, table, column)) {
            sq.execute('DELETE FROM $table WHERE $column = ?', [id]);
          }
        });
      }
      // The new order gets the same display numbers the list had before.
      void reorder(List<Channel> list) {
        final numbers = [for (final c in list) c.extraJson!['disp'] as int]..sort();
        for (var i = 0; i < list.length; i++) {
          sq.execute('UPDATE program_table SET disp_order = ? WHERE id = ?', [numbers[i], list[i].extraJson!['id']]);
        }
      }

      if (tvMoved) reorder(db.tvChannels);
      if (radioMoved) reorder(db.radioChannels);
    })!;
  }
}
