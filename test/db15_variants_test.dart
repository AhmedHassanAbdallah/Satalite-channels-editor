import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/codecs/dvb_text.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_db15s_parser.dart';

Uint8List _header(int sats, int tps, int tv, int radio) {
  final h = ByteData(24);
  'db15'.codeUnits.asMap().forEach((i, c) => h.setUint8(i, c));
  h.setUint8(4, 0x53);
  h.setUint8(5, 0x01);
  h.setUint32(8, tps, Endian.little);
  h.setUint32(12, tv, Endian.little);
  h.setUint32(16, radio, Endian.little);
  h.setUint32(20, sats, Endian.little);
  return h.buffer.asUint8List();
}

Uint8List _sat32(String name, int tenths, {bool west = true}) {
  final s = Uint8List(32);
  s[0] = west ? 0x1e : 0x0e;
  s.setRange(4, 4 + name.length, name.codeUnits);
  ByteData.sublistView(s).setUint16(20, tenths, Endian.little);
  return s;
}

/// Combo transponder: fields from T-36 (id +0, pol +3, freq +4, SR +8, sat +10).
Uint8List _comboTp(int size, int freq, int pol, int sat, int id) {
  final t = ByteData(size);
  final c = size - 36;
  t.setUint16(c, id, Endian.little);
  t.setUint8(c + 3, pol);
  t.setUint16(c + 4, freq, Endian.little);
  t.setUint16(c + 8, 27500, Endian.little);
  t.setUint16(c + 10, sat, Endian.little);
  return t.buffer.asUint8List();
}

/// Combo channel: [name 40][flag][kind][u16 number][body: tp, SID ...].
Uint8List _comboCh(int size, String name, int kind, int tp, int sid) {
  final c = Uint8List(size);
  for (var i = 48; i < size; i++) {
    c[i] = 0x5A;
  }
  c.setRange(0, name.length, name.codeUnits);
  c[41] = kind;
  ByteData.sublistView(c)
    ..setUint16(44, tp, Endian.little)
    ..setUint16(46, sid, Endian.little);
  return c;
}

/// Standard channel: [flag][kind][name 42][body].
Uint8List _stdCh(int size, List<int> name, int kind, int tp, int sid) {
  final c = Uint8List(size);
  for (var i = 48; i < size; i++) {
    c[i] = 0x5A;
  }
  c[1] = kind;
  c.setRange(2, 2 + name.length, name);
  ByteData.sublistView(c)
    ..setUint16(44, tp, Endian.little)
    ..setUint16(46, sid, Endian.little);
  return c;
}

void main() {
  final parser = SunplusDb15sParser();

  test('Combo 16M with 4 bytes before the satellites', () {
    final b = BytesBuilder()
      ..add(_header(1, 2, 2, 1))
      ..add([0x11, 0, 0, 0])
      ..add(_sat32('Nilesat', 70))
      ..add(_comboTp(36, 11747, 1, 0, 0))
      ..add(_comboTp(36, 12034, 0, 0, 1))
      ..add(_comboCh(112, 'MBC 1', 1, 0, 11))
      ..add(_comboCh(112, 'MBC 2', 1, 1, 12))
      ..add(_comboCh(112, 'Nogoum FM', 2, 1, 13));
    final file = b.toBytes();
    final db = parser.parse(file, fileName: 'c.bin');
    expect(db.formatMeta['layout'].toString(), 'Combo 32+4/36/112');
    expect(db.satellites.single.name, 'Nilesat');
    // 32-byte satellites have no verified East/West flag (real Combo files
    // carry 0x11 in byte 0 for any satellite), so the position stays unknown.
    expect(db.satellites.single.orbitalPosition, isNull);
    expect(db.transponders.map((t) => t.frequencyMhz), [11747, 12034]);
    expect(db.tvChannels.map((c) => c.sid), [11, 12]);
    expect(parser.export(db), file);
  });

  test('Combo 32/52/116', () {
    final b = BytesBuilder()
      ..add(_header(1, 1, 2, 0))
      ..add(_sat32('Nilesat', 70))
      ..add(_comboTp(52, 11747, 1, 0, 118))
      ..add(_comboCh(116, 'Al Jazeera', 1, 0, 1))
      ..add(_comboCh(116, 'Al Arabiya', 1, 0, 2));
    final file = b.toBytes();
    final db = parser.parse(file, fileName: 'c.bin');
    expect(db.formatMeta['layout'].toString(), 'Combo 32/52/116');
    db.tvChannels[1].name = 'العربية';
    final out = parser.export(db);
    expect(out.length, file.length);
    expect(parser.parse(out, fileName: 'c.bin').tvChannels[1].name, 'العربية');
  });

  test('Combo with mixed 112- and 92-byte channel records', () {
    final b = BytesBuilder()
      ..add(_header(1, 2, 3, 1))
      ..add(_sat32('Nilesat', 70))
      ..add(_comboTp(52, 11747, 1, 0, 0))
      ..add(_comboTp(52, 12034, 0, 0, 1))
      ..add(_comboCh(112, 'SPORT 1', 1, 0, 1))
      ..add(_stdCh(92, 'Nile TV'.codeUnits, 1, 1, 2))
      ..add(_comboCh(112, 'SPORT 2', 1, 0, 3))
      ..add(_stdCh(92, 'Radio Masr'.codeUnits, 2, 1, 4));
    final file = b.toBytes();
    final db = parser.parse(file, fileName: 'm.bin');
    expect(db.formatMeta['layout'].toString(), 'Combo 32/52/112+92');
    expect(db.tvChannels.map((c) => c.name), ['SPORT 1', 'Nile TV', 'SPORT 2']);
    expect(db.tvChannels.map((c) => c.sid), [1, 2, 3]);
    expect(db.radioChannels.single.name, 'Radio Masr');
    expect(parser.export(db), file);

    db.tvChannels[1].name = 'النيل';
    db.tvChannels[2].name = 'سبورت 2';
    final again = parser.parse(parser.export(db), fileName: 'm.bin');
    expect(again.tvChannels.map((c) => c.name), ['SPORT 1', 'النيل', 'سبورت 2']);
  });

  test('builds that store Arabic as UTF-8 get UTF-8 names back', () {
    final arabic = utf8.encode('الجزيرة');
    final b = BytesBuilder()
      ..add(_header(1, 3, 2, 0))
      ..add(_sat32('Nilesat', 70));
    for (final f in [10830, 11747, 12034]) {
      // 20-byte transponder: freq at +4, SR +6, satellite +8, pol +12.
      b.add(Uint8List(20)
        ..[4] = f & 0xFF
        ..[5] = f >> 8
        ..[12] = 1);
    }
    b
      ..add(_stdCh(104, arabic, 1, 0, 1))
      ..add(_stdCh(104, 'Nile TV'.codeUnits, 1, 0, 2));
    final file = b.toBytes();
    final db = parser.parse(file, fileName: 'u.bin');
    expect(db.tvChannels.first.name, 'الجزيرة');
    expect(db.formatMeta['arabicUtf8'], isTrue);
    db.tvChannels[1].name = 'النيل للأخبار';
    final out = parser.export(db);
    // Written as plain UTF-8 like the file's own names, not 0x02 + ISO-8859-6.
    expect(out.sublist(file.length - 104 + 2, file.length - 104 + 2 + 4), utf8.encode('ال'));
    expect(parser.parse(out, fileName: 'u.bin').tvChannels[1].name, 'النيل للأخبار');
  });

  test('DVB text: 0x02 followed by UTF-8 and cutting at a character boundary', () {
    expect(DvbText.decode([0x02, ...utf8.encode('قناة')]), 'قناة');
    final enc = DvbText.encode('قناة', utf8Arabic: true);
    expect(DvbText.cut(enc, 5).length, 4);
  });
}
