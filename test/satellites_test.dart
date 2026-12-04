import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/arabize/arabizer.dart';
import 'package:sat_master_editor/core/arabize/transliterator.dart';
import 'package:sat_master_editor/core/codecs/arabic_codecs.dart';
import 'package:sat_master_editor/core/codecs/text_field.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/core/satellites/satellite_groups.dart';
import 'package:sat_master_editor/core/sync/cloud_frequency_sync.dart';
import 'package:sat_master_editor/plugins/gx/gx_sdx_parser.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_sipdb_parser.dart';
import 'package:sat_master_editor/ui/satellites_screen.dart';

/// Synthetic GX file: [sats] (28 B records), one transponder per satellite,
/// one TV channel per transponder.
(Uint8List, Uint8List) _gxFile(List<String> sats) {
  final p = BytesBuilder();
  for (final name in sats) {
    final s = Uint8List(28);
    s[0] = 0x11;
    s.setRange(1, 1 + name.length, name.codeUnits);
    for (var i = 16; i < 28; i++) {
      s[i] = 0xA5;
    }
    p.add(s);
  }
  for (var i = 0; i < sats.length; i++) {
    final t = ByteData(12);
    t.setUint16(0, 0xAAAA, Endian.little);
    t.setUint16(4, 11000 + i * 100, Endian.little);
    t.setUint16(6, 27500, Endian.little);
    t.setUint16(8, 0x20 | (i << 12), Endian.little); // vertical, no providers, satellite i
    t.setUint16(10, i << 4, Endian.little); // transponder id i
    p.add(t.buffer.asUint8List());
  }
  for (var i = 0; i < sats.length; i++) {
    final name = [0x06, ...'CH $i'.codeUnits];
    final h = ByteData(35);
    h.setUint16(0, 0x5555, Endian.little);
    h.setUint8(4, name.length);
    h.setUint8(5, 0); // audio tracks
    h.setUint16(8, 0x100, Endian.little);
    h.setUint16(12, 100 + i, Endian.little);
    h.setUint16(18, i, Endian.little);
    p.add(h.buffer.asUint8List());
    p.add(name);
    p.add(Uint8List(((name.length + 3) & ~3) - name.length));
  }
  p.add(Uint8List.fromList(List.filled(16, 0x77))); // tail
  final payload = p.toBytes();
  final comp = zlib.encode(payload);
  final hdr = ByteData(64);
  'CDX'.codeUnits.asMap().forEach((i, c) => hdr.setUint8(i, c));
  hdr.setUint32(0x1C, payload.length, Endian.little);
  hdr.setUint16(0x20, sats.length, Endian.little);
  hdr.setUint16(0x22, sats.length, Endian.little);
  hdr.setUint16(0x24, sats.length, Endian.little);
  hdr.setUint16(0x26, 0, Endian.little);
  hdr.setUint16(0x36, 6605, Endian.little);
  hdr.setUint32(0x38, comp.length, Endian.little);
  return ((BytesBuilder()
        ..add(hdr.buffer.asUint8List())
        ..add(comp))
      .toBytes(), payload);
}

Uint8List _payload(Uint8List file) => Uint8List.fromList(zlib.decode(file.sublist(64)));

ReceiverDatabase _db(List<String> sats, {int channelsPerSat = 1}) {
  final satellites = [
    for (var i = 0; i < sats.length; i++) Satellite(id: i, name: sats[i], rawBytes: Uint8List(0)),
  ];
  final tps = [
    for (var i = 0; i < sats.length; i++)
      Transponder(
        id: i,
        satId: i,
        frequencyMhz: 11000 + i,
        symbolRate: 27500,
        polarity: Polarity.horizontal,
        flags: 0,
        rawRecord: Uint8List(0),
      ),
  ];
  final channels = [
    for (var i = 0; i < sats.length; i++)
      for (var k = 0; k < channelsPerSat; k++)
        Channel(
          originalIndex: i * channelsPerSat + k,
          name: 'S$i C$k',
          vpid: 0x100,
          pcrPid: 0x100,
          sid: k,
          pmtPid: 0,
          tpId: i,
          isRadio: false,
          rawRecord: Uint8List(0),
        ),
  ];
  return ReceiverDatabase(
    formatId: 'test',
    formatLabel: 'test',
    sourceFileName: 'x',
    rawFileHeader: Uint8List(0),
    satellites: satellites,
    transponders: tps,
    tvChannels: channels,
    radioChannels: [],
    rawTailSection: Uint8List(0),
  );
}

void main() {
  group('text fields', () {
    test('only the old text and its terminator are cleared', () {
      final rec = Uint8List.fromList([...'LONGNAME'.codeUnits, 0, 9, 9, 9]);
      writeTextField(rec, 0, 12, 'AB'.codeUnits);
      expect(rec, [0x41, 0x42, 0, 0, 0, 0, 0, 0, 0, 9, 9, 9]);
    });

    test('space padding is kept', () {
      final rec = Uint8List.fromList([...'ABCDEF  '.codeUnits, 0, 9]);
      writeTextField(rec, 0, 10, 'XY'.codeUnits);
      expect(String.fromCharCodes(rec.sublist(0, 8)), 'XY      ');
      expect(rec.sublist(8), [0, 9]);
    });
  });

  group('GX satellite names', () {
    final parser = GxSdxParser();

    test('export without edits keeps the payload byte-identical', () {
      final (file, payload) = _gxFile(['NILESAT', 'HOTBIRD']);
      final db = parser.parse(file, fileName: 'a.sdx');
      expect(db.satellites.map((s) => s.name), ['NILESAT', 'HOTBIRD']);
      expect(_payload(parser.export(db)), payload);
    });

    test('rename changes only the name bytes of that satellite', () {
      final (file, payload) = _gxFile(['NILESAT', 'HOTBIRD']);
      final db = parser.parse(file, fileName: 'a.sdx');
      db.satellites.first.name = 'Nile 7W';
      final out = _payload(parser.export(db));
      expect(out.length, payload.length);
      for (var i = 0; i < out.length; i++) {
        if (i >= 1 && i < 1 + 'NILESAT'.length + 1) continue;
        expect(out[i], payload[i], reason: 'byte $i changed');
      }
      final again = parser.parse(parser.export(db), fileName: 'a.sdx');
      expect(again.satellites.map((s) => s.name), ['Nile 7W', 'HOTBIRD']);
      expect(again.tvChannels.map((c) => c.name), ['CH 0', 'CH 1']);
    });
  });

  test('SIPDB satellite rename keeps the checksum valid', () {
    final b = BytesBuilder();
    final hdr = Uint8List(32);
    hdr.setRange(0, 4, [0x30, 0x00, 0x49, 0x53]);
    hdr.setRange(14, 21, 'SIPSATA'.codeUnits);
    hdr[23] = 1;
    final hbd = ByteData.sublistView(hdr);
    hbd.setUint16(24, 1, Endian.little);
    hbd.setUint16(26, 1, Endian.little);
    b.add(hdr);
    final sat = Uint8List(36)..setRange(4, 11, 'NILESAT'.codeUnits);
    sat.fillRange(24, 36, 0x5A);
    b.add(sat);
    final tp = ByteData(16)
      ..setUint16(0, 11747, Endian.little)
      ..setUint16(2, 27500, Endian.little);
    b.add(tp.buffer.asUint8List());
    final ch = Uint8List(88)..setRange(2, 6, 'Test'.codeUnits);
    ByteData.sublistView(ch).setUint16(52, 0x100, Endian.little);
    b.add(ch);
    final parser = SunplusSipdbParser();
    final db = parser.parse(parser.export(parser.parse(b.toBytes(), fileName: 's.bin')), fileName: 's.bin');
    db.satellites.single.name = 'Nilesat 201';
    final out = parser.export(db);
    var sum = 0;
    for (final v in out.sublist(32)) {
      sum = (sum + v) & 0xFFFFFFFF;
    }
    expect(ByteData.sublistView(out).getUint32(8, Endian.little), sum);
    expect(out.sublist(32 + 24, 32 + 36), sat.sublist(24));
    expect(parser.parse(out, fileName: 's.bin').satellites.single.name, 'Nilesat 201');
  });

  group('satellite groups', () {
    test('satellites on one dish position form one group', () {
      final db = _db([
        'Nilesat 201',
        'Eutelsat 8 West B',
        'Hotbird 13E',
        'Badr 4',
        "Es'hail 2",
        'Astra 2E/2F 28.2E',
        'My Sat',
      ]);
      final g = SatelliteGrouping.build(db);
      expect(g.groups.map((e) => e.label).toList(), [
        'نايل سات 7 غرب',
        'هوت بيرد 13 شرق',
        'عرب سات / بدر 26 شرق',
        'Astra 2E/2F 28.2E 28.2 شرق',
        'My Sat',
      ]);
      expect(g.groups.first.satelliteIds, {0, 1});
      expect(g.groupOf(db.tvChannels[1]), same(g.groups.first));
      expect(g.groups[2].satelliteIds, {3, 4});
    });

    test('a satellite with Nilesat frequencies joins the Nilesat group', () {
      final db = _db(['Nilesat', 'SAT 2']);
      final extra = [
        for (final f in [11747, 11766, 11785])
          Transponder(
            id: 10 + f,
            satId: 1,
            frequencyMhz: f,
            symbolRate: 27500,
            polarity: Polarity.horizontal,
            flags: 0,
            rawRecord: Uint8List(0),
          ),
      ];
      db.transponders.removeLast();
      db.transponders.addAll(extra);
      final feed = [
        for (final f in [11747, 11766, 11785, 12000])
          CloudTransponder(frequencyMhz: f, polarity: Polarity.horizontal, symbolRate: 27500, fec: '5/6'),
      ];
      expect(SatelliteGrouping.build(db).groups.length, 2);
      final g = SatelliteGrouping.build(db, nilesat: feed);
      expect(g.groups.first.satelliteIds, {0, 1});
    });

    test('channels without a satellite go to the unknown group', () {
      final db = _db(['Nilesat']);
      db.tvChannels.add(Channel(
        originalIndex: 9,
        name: 'X',
        vpid: 1,
        pcrPid: 1,
        sid: 1,
        pmtPid: 1,
        tpId: 99,
        isRadio: false,
        rawRecord: Uint8List(0),
      ));
      final g = SatelliteGrouping.build(db);
      expect(g.groupOf(db.tvChannels.last)!.isUnknown, isTrue);
      expect(g.groupOf(db.tvChannels.last)!.satelliteIds, {unknownSatelliteId});
    });
  });

  group('arabize every channel', () {
    const names = [
      'Nahar Drama', 'CBC Sofra', 'MBC2', 'Al Nahar TV', 'ART Aflam 1', 'Rotana Khalijia',
      'Sky News Arabia', 'Panorama Food', 'Melody Hits', 'Sada El Balad', 'Koky Kids',
      'Mekameleen', 'Funoon', 'Zee Alwan', 'Quraan Kareem', 'XYZ 4K', 'Elsharq', 'Ten',
      'Watania 2', 'Al Qahera News', 'Iqraa', 'beIN Sports', 'Q', 'Channel 1+',
    ];

    test('transliteration stays encodable in both receiver codecs', () {
      const t = Transliterator();
      for (final n in names) {
        final ar = t.transliterate(n);
        expect(ar, isNotNull, reason: n);
        expect(containsArabic(ar!), isTrue, reason: n);
        expect(Windows1256Codec.decode(Windows1256Codec.encode(ar)), ar, reason: n);
        expect(Iso88596Codec.decode(Iso88596Codec.encode(ar)), ar, reason: n);
      }
      expect(t.transliterate('قناة'), isNull);
      expect(t.transliterate('1234'), isNull);
    });

    test('every Latin channel gets a name when transliteration is on', () {
      final db = _db(['Nilesat'], channelsPerSat: names.length);
      for (var i = 0; i < names.length; i++) {
        db.tvChannels[i].name = names[i];
      }
      final arabizer = Arabizer(ChannelNameDictionary(version: 1, entries: const [
        ArabicNameEntry(latin: ['MBC2'], arabic: ['إم بي سي 2']),
      ]));
      final off = arabizer.propose(db: db, maxLength: 16);
      expect(off.proposals.length, 1);
      final on = arabizer.propose(db: db, maxLength: 16, transliterateUnknown: true);
      expect(on.notFound, isEmpty);
      expect(on.proposals.length, names.length);
      expect(on.proposals.where((p) => !p.approximate).single.newName, 'إم بي سي 2');
      for (final p in on.proposals) {
        expect(p.newName.length, lessThanOrEqualTo(16), reason: p.newName);
      }
    });
  });

  test('satellite name rules follow the format', () {
    final gx = GxSdxParser();
    expect(satelliteNameError(gx, 'Nilesat 7W'), isNull);
    expect(satelliteNameError(gx, 'نايل سات'), isNotNull);
    expect(satelliteNameError(gx, 'A' * 15), isNotNull);
    expect(satelliteNameError(gx, ''), isNotNull);
  });
}
