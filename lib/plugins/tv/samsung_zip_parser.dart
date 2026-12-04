import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/models/receiver_database.dart';
import '../sqlite_bytes.dart';

/// Samsung smart TVs: `Channel_list_T-*.zip` with an SQLite file `dvbs`
/// (satellite channels). `SRV` holds the services (srvName, srvType 2/10 =
/// radio, major = channel number, chId), `CHNL` the transponders (freq in
/// kHz, sr, pol 1 = H). Names are UTF-16 text with each byte pair swapped.
///
/// Export edits a copy of `dvbs` (names, numbers, deleted services and their
/// rows in SRV_DVB / SRV_FAV / SRV_EXT_APP / SRV_GENRE) and puts it back in
/// the zip next to the other entries. Nothing changed = the original bytes.
/// Experimental: not yet confirmed on a TV.
class SamsungZipParser implements ReceiverFormatPlugin {
  @override
  String get formatId => 'samsung_zip';

  @override
  String get displayName => 'Samsung TV (.zip)';

  @override
  int get maxNameChars => 32;

  @override
  int get maxSatelliteNameChars => 0;

  @override
  bool get satelliteNameAllowsArabic => false;

  static Uint8List? dvbs(Uint8List zip) {
    if (zip.length < 4 || zip[0] != 0x50 || zip[1] != 0x4B) return null;
    try {
      final archive = ZipDecoder().decodeBytes(zip);
      for (final f in archive.files) {
        if (f.name == 'dvbs' && f.isFile) {
          final b = f.readBytes();
          return b != null && isSqlite(b) ? b : null;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  @override
  bool canParse(Uint8List bytes) => dvbs(bytes) != null;

  /// Readable name from the stored value (swapped UTF-16 text, or a blob).
  static String decodeName(Object? v) {
    if (v == null) return '';
    final List<int> b;
    if (v is Uint8List) {
      b = v; // stored as bytes: UTF-16BE
    } else {
      final s = '$v';
      b = [
        for (final u in s.codeUnits) ...[u & 0xFF, u >> 8]
      ]; // swap each pair
    }
    final codes = [for (var i = 0; i + 1 < b.length; i += 2) (b[i] << 8) | b[i + 1]];
    while (codes.isNotEmpty && codes.last == 0) {
      codes.removeLast();
    }
    return String.fromCharCodes(codes).trim();
  }

  /// Value to store for [name], in the same kind (text or blob) as [like].
  static Object encodeName(String name, Object? like) {
    if (like is Uint8List) {
      return Uint8List.fromList([
        for (final u in name.codeUnits) ...[u >> 8, u & 0xFF]
      ]);
    }
    return String.fromCharCodes([for (final u in name.codeUnits) ((u & 0xFF) << 8) | (u >> 8)]);
  }

  static bool _isRadio(Object? type) => type == 2 || type == 10 || '$type' == '2' || '$type' == '10';

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final db = dvbs(bytes);
    if (db == null) throw const FormatException('ملف سامسونج من غير قاعدة dvbs.');
    final tv = <Channel>[];
    final radio = <Channel>[];
    final tps = <Transponder>[];
    withSqliteBytes(db, (sq) {
      for (final r in sq.select('SELECT chId, freq, sr, pol FROM CHNL')) {
        final freq = (r['freq'] as num?)?.toInt() ?? 0;
        final h = '${r['pol']}' == '1';
        tps.add(Transponder(
          id: (r['chId'] as num?)?.toInt() ?? 0,
          satId: -1,
          frequencyMhz: freq > 100000 ? (freq / 1000).round() : freq,
          symbolRate: (r['sr'] as num?)?.toInt() ?? 0,
          polarity: h ? Polarity.horizontal : Polarity.vertical,
          flags: 0,
          rawRecord: Uint8List(0),
        ));
      }
      var i = 0;
      final canHide = hasSqliteColumn(sq, 'SRV', 'hidden');
      final cols = 'srvId, srvName, srvType, major, chId${canHide ? ', hidden' : ''}';
      for (final r in sq.select('SELECT $cols FROM SRV ORDER BY major, srvId')) {
        final hidden = canHide && r['hidden'] is num ? r['hidden'] != 0 : null;
        final isRadio = _isRadio(r['srvType']);
        final name = decodeName(r['srvName']);
        (isRadio ? radio : tv).add(Channel(
          originalIndex: i++,
          name: name,
          vpid: 0,
          pcrPid: 0,
          sid: 0,
          pmtPid: 0,
          tpId: (r['chId'] as num?)?.toInt() ?? -1,
          isRadio: isRadio,
          rawRecord: Uint8List(0),
          extraJson: {
            'id': r['srvId'],
            'name': name,
            'stored': r['srvName'],
            'major': (r['major'] as num?)?.toInt() ?? 0,
            'hidden': hidden,
          },
          hidden: hidden,
        ));
      }
    });
    if (tv.isEmpty && radio.isEmpty) throw const FormatException('ملف سامسونج من غير قنوات.');
    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: 'Samsung TV (.zip)',
      sourceFileName: fileName,
      rawFileHeader: Uint8List(0),
      satellites: [],
      transponders: tps,
      tvChannels: tv,
      radioChannels: radio,
      rawTailSection: Uint8List(0),
      formatMeta: {
        'original': bytes,
        'ids': [
          for (final c in [...tv, ...radio]) c.extraJson!['id']
        ],
        'order': [
          for (final c in [...tv, ...radio]) c.originalIndex
        ],
      },
    );
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final original = db.formatMeta['original'] as Uint8List;
    final all = db.allChannels;
    final order = db.formatMeta['order'] as List<int>;
    final moved = all.length != order.length ||
        [for (var i = 0; i < all.length; i++) all[i].originalIndex != order[i]].any((x) => x);
    final renamed = all.where((c) => c.name != c.extraJson!['name']).toList();
    final hid = all.where((c) => c.hidden != null && c.hidden != c.extraJson!['hidden']).toList();
    if (!moved && renamed.isEmpty && hid.isEmpty) return original;

    final keep = {for (final c in all) c.extraJson!['id']};
    final deleted = (db.formatMeta['ids'] as List).where((id) => !keep.contains(id)).toList();
    final newDb = withSqliteBytes(dvbs(original)!, write: true, (Database sq) {
      for (final c in renamed) {
        sq.execute('UPDATE SRV SET srvName = ? WHERE srvId = ?',
            [encodeName(c.name, c.extraJson!['stored']), c.extraJson!['id']]);
      }
      for (final c in hid) {
        sq.execute('UPDATE SRV SET hidden = ? WHERE srvId = ?', [c.hidden! ? 1 : 0, c.extraJson!['id']]);
      }
      for (final id in deleted) {
        for (final t in ['SRV', 'SRV_DVB', 'SRV_FAV', 'SRV_EXT_APP', 'SRV_GENRE']) {
          if (hasSqliteTable(sq, t) && hasSqliteColumn(sq, t, 'srvId')) {
            sq.execute('DELETE FROM $t WHERE srvId = ?', [id]);
          }
        }
      }
      if (moved) {
        for (final list in [db.tvChannels, db.radioChannels]) {
          for (var k = 0; k < list.length; k++) {
            sq.execute('UPDATE SRV SET major = ? WHERE srvId = ?', [k + 1, list[k].extraJson!['id']]);
          }
        }
      }
    })!;

    final archive = ZipDecoder().decodeBytes(original);
    final out = Archive();
    for (final f in archive.files) {
      if (f.name == 'dvbs' && f.isFile) {
        out.addFile(ArchiveFile.bytes('dvbs', newDb)..lastModTime = f.lastModTime);
      } else {
        out.addFile(f);
      }
    }
    return ZipEncoder().encodeBytes(out);
  }
}
