import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/plugins/gx/gx_sdx_parser.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_db15s_parser.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_sipdb_parser.dart';

/// A channel of the synthetic GX file.
class _Ch {
  final List<int> name; // with its 0x01/0x06 marker
  final int tp;
  final int vpid;
  final int tracks;
  final List<int> pad; // bytes after the name up to 4-byte alignment
  final bool extra; // chip 100: 4 more bytes after the tracks
  const _Ch(this.name, this.tp, {this.vpid = 0x100, this.tracks = 1, this.pad = const [], this.extra = false});
}

/// GX file with the field layout of [chip] (6605 or 100) and channel
/// headers of [header] bytes (35, 36 or 42).
Uint8List _gx({
  required int chip,
  required int header,
  required List<String> sats,
  required List<(int freq, bool vertical, int sat, List<String> providers)> tps,
  required List<_Ch> tv,
  List<_Ch> radio = const [],
}) {
  final p = BytesBuilder();
  for (final name in sats) {
    final s = Uint8List(28);
    final at = chip == 100 ? 0 : 1;
    if (chip != 100) s[0] = 0x01;
    s.setRange(at, at + name.length, name.codeUnits);
    p.add(s);
  }
  for (var i = 0; i < tps.length; i++) {
    final (freq, vertical, sat, providers) = tps[i];
    final t = ByteData(12);
    t.setUint16(0, 0xAAAA, Endian.little);
    final lens = [for (final pr in providers) pr.length];
    if (lens.length == 1) {
      t.setUint8(2, lens[0]);
    } else {
      for (var k = 0; k < lens.length; k++) {
        final byte = 2 + k ~/ 2;
        t.setUint8(byte, t.getUint8(byte) | (lens[k] << (k.isOdd ? 4 : 0)));
      }
    }
    t.setUint16(4, freq, Endian.little);
    t.setUint16(6, 27500, Endian.little);
    final flags = chip == 100
        ? (sat << 10) | (vertical ? 0x08 : 0) | providers.length
        : ((sat & 0x0F) << 12) | (vertical ? 0x20 : 0) | (providers.length << 2);
    t.setUint16(8, flags, Endian.little);
    t.setUint16(10, chip == 100 ? i << 2 : (i << 4) | (sat >> 4), Endian.little);
    p.add(t.buffer.asUint8List());
    for (final pr in providers) {
      p.add(pr.codeUnits);
      p.add(Uint8List(((pr.length + 3) & ~3) - pr.length));
    }
  }
  for (final c in [...tv, ...radio]) {
    final h = ByteData(header);
    h.setUint16(0, 0x5555, Endian.little);
    h.setUint8(4, c.name.length);
    h.setUint8(5, c.tracks);
    h.setUint16(8, c.vpid, Endian.little);
    h.setUint16(12, 300 + c.tp, Endian.little);
    h.setUint16(18, c.tp, Endian.little);
    if (c.extra) h.setUint8(0x17, 0x40);
    p.add(h.buffer.asUint8List());
    p.add(c.name);
    final padLen = ((c.name.length + 3) & ~3) - c.name.length;
    p.add(c.pad.isEmpty ? Uint8List(padLen) : c.pad);
    for (var k = 0; k < c.tracks; k++) {
      p.add([0x11, 0x01, 0x90, 0x00, 0, 0, 0, k]);
    }
    if (c.extra) p.add([0x16, 0, 0, 0x08]);
  }
  p.add(Uint8List.fromList(List.filled(20, 0x77))); // favourites and settings
  final payload = p.toBytes();
  final comp = zlib.encode(payload);
  final hdr = ByteData(64);
  'CDX'.codeUnits.asMap().forEach((i, c) => hdr.setUint8(i, c));
  hdr.setUint32(0x1C, payload.length, Endian.little);
  hdr.setUint16(0x20, sats.length, Endian.little);
  hdr.setUint16(0x22, tps.length, Endian.little);
  hdr.setUint16(0x24, tv.length, Endian.little);
  hdr.setUint16(0x26, radio.length, Endian.little);
  hdr.setUint16(0x36, chip, Endian.little);
  hdr.setUint32(0x38, comp.length, Endian.little);
  return (BytesBuilder()
        ..add(hdr.buffer.asUint8List())
        ..add(comp))
      .toBytes();
}

List<int> _latin(String s) => [0x01, ...s.codeUnits];

void main() {
  final gx = GxSdxParser();
  final sats = ['Nilesat', for (var i = 1; i < 18; i++) 'Sat $i'];
  final tps = [
    (11747, false, 0, <String>[]),
    (12034, true, 17, ['Nile TV', 'ERTU', 'Egypt', 'Cairo 1']), // four providers
    (11900, true, 0, ['A long provider name']), // one provider: length in a whole byte
  ];

  for (final (chip, header) in [(6605, 35), (6605, 42), (100, 36)]) {
    test('GX chip $chip with $header-byte channel headers', () {
      final file = _gx(
        chip: chip,
        header: header,
        sats: sats,
        tps: tps,
        tv: [
          const _Ch([0x01, 0x4D, 0x42, 0x43, 0x20], 0, pad: [0x20, 0x44, 0x68]), // "MBC " + odd padding
          _Ch(_latin('Data service'), 1, vpid: 0x1FFF, tracks: 0), // no video, still a TV entry
          _Ch(_latin('Nile Drama'), 2, extra: chip == 100),
        ],
        radio: [_Ch(_latin('Nogoum FM'), 1, vpid: 0x1FFF)],
      );
      final db = gx.parse(file, fileName: 'a.sdx');
      expect(db.tvChannels.map((c) => c.name), ['MBC', 'Data service', 'Nile Drama']);
      expect(db.radioChannels.map((c) => c.name), ['Nogoum FM']);
      expect(db.transponders.map((t) => t.satId), [0, 17, 0]);
      expect(db.transponders.map((t) => t.polarity), [Polarity.horizontal, Polarity.vertical, Polarity.vertical]);
      expect(db.transponders.map((t) => t.id), [0, 1, 2]);
      expect(db.tvChannels.map((c) => c.tpId), [0, 1, 2]);

      // Unchanged: the very same bytes.
      expect(gx.export(db), file);

      // Edited: the names change, everything else survives.
      db.tvChannels[2].name = 'Nile Drama HD';
      db.satellites[0].name = 'Nile 7W';
      db.tvChannels.insert(0, db.tvChannels.removeAt(2));
      final again = gx.parse(gx.export(db), fileName: 'a.sdx');
      expect(again.tvChannels.map((c) => c.name), ['Nile Drama HD', 'MBC', 'Data service']);
      expect(again.tvChannels[2].vpid, 0x1FFF);
      expect(again.radioChannels.single.name, 'Nogoum FM');
      expect(again.rawTailSection, db.rawTailSection);
      expect(again.satellites.map((s) => s.name).take(2), ['Nile 7W', 'Sat 1']);
    });
  }

  test('db15 with 88-byte TV and 92-byte radio records (BlueMenu V2, Royal 1NET-64)', () {
    Uint8List ch(int size, String name, int kind, int tp) {
      final c = Uint8List(size);
      c[1] = kind;
      c.setRange(2, 2 + name.length, name.codeUnits);
      ByteData.sublistView(c)
        ..setUint16(44, tp, Endian.little)
        ..setUint16(46, 500 + tp, Endian.little);
      for (var i = 48; i < size; i++) {
        c[i] = 0x5A;
      }
      return c;
    }

    final h = ByteData(24);
    'db15'.codeUnits.asMap().forEach((i, c) => h.setUint8(i, c));
    h
      ..setUint8(4, 0x53)
      ..setUint8(5, 0x01)
      ..setUint32(8, 2, Endian.little)
      ..setUint32(12, 3, Endian.little)
      ..setUint32(16, 2, Endian.little)
      ..setUint32(20, 1, Endian.little);
    final sat = Uint8List(36)..setRange(4, 11, 'Nilesat'.codeUnits);
    Uint8List tp(int freq, int id) {
      final t = ByteData(16)
        ..setUint16(0, freq, Endian.little)
        ..setUint16(2, 27500, Endian.little)
        ..setUint16(6, id, Endian.little)
        ..setUint8(8, 1);
      return t.buffer.asUint8List();
    }

    final file = (BytesBuilder()
          ..add(h.buffer.asUint8List())
          ..add(sat)
          ..add(tp(11747, 0))
          ..add(tp(12034, 1))
          ..add(ch(88, 'MBC 1', 1, 0))
          ..add(ch(88, 'MBC 2', 1, 1))
          ..add(ch(88, 'MBC 3', 1, 1))
          ..add(ch(92, 'Nogoum FM', 2, 0))
          ..add(ch(92, 'Radio Masr', 2, 1)))
        .toBytes();
    final p = SunplusDb15sParser();
    final db = p.parse(file, fileName: 'a.bin');
    expect(db.formatLabel, contains('36/16/88/r92'));
    expect(db.tvChannels.map((c) => c.name), ['MBC 1', 'MBC 2', 'MBC 3']);
    expect(db.radioChannels.map((c) => c.name), ['Nogoum FM', 'Radio Masr']);
    expect(db.radioChannels.map((c) => c.sid), [500, 501]);
    expect(p.export(db), file);

    db.radioChannels.insert(0, db.radioChannels.removeAt(1));
    db.radioChannels[0].name = 'Masr FM';
    final again = p.parse(p.export(db), fileName: 'a.bin');
    expect(again.radioChannels.map((c) => c.name), ['Masr FM', 'Nogoum FM']);
  });

  test('SIPDB: a TV entry without video stays in the TV list', () {
    final hdr = Uint8List(32);
    hdr.setRange(0, 4, [0x30, 0x00, 0x49, 0x53]);
    hdr.setRange(0x0E, 0x15, 'SIPSATA'.codeUnits);
    hdr[0x17] = 1;
    final hb = ByteData.sublistView(hdr)
      ..setUint16(0x18, 1, Endian.little)
      ..setUint16(0x1A, 2, Endian.little)
      ..setUint16(0x1C, 1, Endian.little);
    Uint8List ch(String name, int vpid) {
      final c = Uint8List(88);
      c.setRange(2, 2 + name.length, name.codeUnits);
      ByteData.sublistView(c)
        ..setUint16(40, 0, Endian.little)
        ..setUint16(52, vpid, Endian.little)
        ..setUint16(82, 7, Endian.little);
      return c;
    }

    final body = (BytesBuilder()
          ..add(Uint8List(36))
          ..add(Uint8List(16))
          ..add(ch('MBC 1', 0x100))
          ..add(ch('Data', 0x1FFF))
          ..add(ch('Nogoum FM', 0x1FFF)))
        .toBytes();
    hb.setUint32(4, body.length, Endian.little);
    var sum = 0;
    for (final b in body) {
      sum = (sum + b) & 0xFFFFFFFF;
    }
    hb.setUint32(8, sum, Endian.little);
    final file = (BytesBuilder()
          ..add(hdr)
          ..add(body))
        .toBytes();
    final p = SunplusSipdbParser();
    final db = p.parse(file, fileName: 'a.bin');
    expect(db.tvChannels.map((c) => c.name), ['MBC 1', 'Data']);
    expect(db.radioChannels.map((c) => c.name), ['Nogoum FM']);
    expect(p.export(db), file);
  });
}
