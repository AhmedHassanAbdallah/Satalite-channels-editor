import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/codecs/arabic_codecs.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_db15s_parser.dart';

/// Synthetic standard-layout db15S file: 1 satellite (36 B), 2 transponders
/// (36 B, core at +16), 2 TV channels (88 B), no tail.
Uint8List _buildFile() {
  const satSz = 36, tpSz = 36, chSz = 88;
  final b = BytesBuilder();

  final hdr = ByteData(24);
  'db15S'.codeUnits.asMap().forEach((i, c) => hdr.setUint8(i, c));
  hdr.setUint8(5, 0x01);
  hdr.setUint32(8, 2, Endian.little); // transponders
  hdr.setUint32(12, 2, Endian.little); // TV
  hdr.setUint32(16, 0, Endian.little); // radio
  hdr.setUint32(20, 1, Endian.little); // satellites
  b.add(hdr.buffer.asUint8List());

  final sat = Uint8List(satSz);
  sat[0] = 0x10; // West
  sat.setRange(4, 4 + 'NILESAT'.length, 'NILESAT'.codeUnits);
  for (var i = 20; i < satSz; i++) {
    sat[i] = 0xA5; // "unknown" bytes after the name field
  }
  ByteData.sublistView(sat).setUint16(satSz - 12, 70, Endian.little); // 7.0°
  b.add(sat);

  for (final (freq, pol) in [(11747, 1), (12034, 0)]) {
    final tp = ByteData(tpSz);
    tp.setUint16(16, freq, Endian.little);
    tp.setUint16(18, 27500, Endian.little);
    tp.setUint16(20, 0, Endian.little); // satellite index
    tp.setUint8(24, pol);
    b.add(tp.buffer.asUint8List());
  }

  for (final (name, tp, sid) in [('Al Jazeera', 0, 101), ('Rotana Cinema', 1, 202)]) {
    final ch = ByteData(chSz);
    for (var i = 0; i < chSz; i++) {
      ch.setUint8(i, 0xA5); // "unknown" bytes that must survive export
    }
    ch.setUint8(0, 0); // flag
    ch.setUint8(1, 1); // kind: TV
    for (var i = 2; i < 44; i++) {
      ch.setUint8(i, 0);
    }
    name.codeUnits.asMap().forEach((i, c) => ch.setUint8(2 + i, c));
    ch.setUint16(44, tp, Endian.little);
    ch.setUint16(56, 0x0100, Endian.little); // video PID (not radio)
    ch.setUint16(46, sid, Endian.little); // body + 2
    b.add(ch.buffer.asUint8List());
  }
  return b.toBytes();
}

void main() {
  final parser = SunplusDb15sParser();

  test('reads satellite index of each transponder', () {
    final db = parser.parse(_buildFile(), fileName: 'db.bin');
    expect(db.tvChannels.map((c) => c.name), ['Al Jazeera', 'Rotana Cinema']);
    expect(db.transponders.map((t) => t.satId), [0, 0]);
    expect(db.satelliteOfChannel(db.tvChannels[1])?.name, 'NILESAT');
  });

  test('export without edits is byte-identical', () {
    final file = _buildFile();
    final db = parser.parse(file, fileName: 'db.bin');
    expect(parser.export(db), file);
  });

  test('renaming changes only the name field of that channel', () {
    final file = _buildFile();
    final db = parser.parse(file, fileName: 'db.bin');
    db.tvChannels.first.name = 'قناة الجزيرة الإخبارية';
    final out = parser.export(db);

    expect(out.length, file.length);
    const ch0 = 24 + 36 + 2 * 36;
    for (var i = 0; i < out.length; i++) {
      if (i >= ch0 + 2 && i < ch0 + 44) continue; // name field
      expect(out[i], file[i], reason: 'byte $i changed');
    }
    expect(out[ch0 + 2], 0x02, reason: 'Arabic marker');
    expect(parser.parse(out, fileName: 'db.bin').tvChannels.first.name, 'قناة الجزيرة الإخبارية');
    expect(Iso88596Codec.decode(out.sublist(ch0 + 3, ch0 + 44)), 'قناة الجزيرة الإخبارية');
  });

  test('reordering and deleting keep each record intact', () {
    final file = _buildFile();
    final db = parser.parse(file, fileName: 'db.bin');
    final second = db.tvChannels.removeAt(1);
    db.tvChannels.insert(0, second);
    final out = parser.export(db);
    const ch0 = 24 + 36 + 2 * 36;
    expect(out.sublist(ch0, ch0 + 88), file.sublist(ch0 + 88, ch0 + 176));

    db.removeChannels({db.tvChannels.last});
    final smaller = parser.export(db);
    expect(smaller.length, file.length - 88);
    expect(ByteData.sublistView(smaller).getUint32(12, Endian.little), 1);
  });

  test('reads the orbital position of a satellite', () {
    final db = parser.parse(_buildFile(), fileName: 'db.bin');
    expect(db.satellites.single.orbitalPosition, -7.0);
  });

  test('renaming a satellite changes only its name bytes', () {
    final file = _buildFile();
    final db = parser.parse(file, fileName: 'db.bin');
    db.satellites.single.name = 'Nilesat 7W';
    final out = parser.export(db);
    expect(out.length, file.length);
    const sat0 = 24;
    for (var i = 0; i < out.length; i++) {
      if (i >= sat0 + 4 && i < sat0 + 4 + 'Nilesat 7W'.length + 1) continue;
      expect(out[i], file[i], reason: 'byte $i changed');
    }
    final again = parser.parse(out, fileName: 'db.bin');
    expect(again.satellites.single.name, 'Nilesat 7W');
    expect(again.tvChannels.map((c) => c.name), ['Al Jazeera', 'Rotana Cinema']);

    db.satellites.single.name = 'نايل سات';
    final ar = parser.export(db);
    expect(ar[sat0 + 4], 0x02, reason: 'Arabic marker');
    expect(parser.parse(ar, fileName: 'db.bin').satellites.single.name, 'نايل سات');
    for (var i = sat0 + 20; i < sat0 + 36; i++) {
      expect(ar[i], file[i], reason: 'byte $i after the name field changed');
    }
  });
}
