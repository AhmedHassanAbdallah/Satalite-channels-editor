import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sat_master_editor/core/arabize/arabizer.dart';
import 'package:sat_master_editor/core/arabize/online_name_lookup.dart';
import 'package:sat_master_editor/core/arabize/transliterator.dart';
import 'package:sat_master_editor/core/codecs/arabic_codecs.dart';
import 'package:sat_master_editor/core/codecs/dvb_text.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/plugins/chmax/chmax_chl_parser.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_db15s_parser.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_sipdb_parser.dart';

/// db15 file in [l]'s layout: one satellite, two transponders, [names] as
/// TV channels. Unknown bytes are 0xA5; the channel number field of Combo
/// records is set to 0x4242.
Uint8List _db15(Db15Layout l, List<String> names, {int variant = 0x0153}) {
  final b = BytesBuilder();
  final hdr = ByteData(24);
  'db15'.codeUnits.asMap().forEach((i, c) => hdr.setUint8(i, c));
  hdr.setUint16(4, variant, Endian.little);
  hdr.setUint32(8, 2, Endian.little);
  hdr.setUint32(12, names.length, Endian.little);
  hdr.setUint32(16, 0, Endian.little);
  hdr.setUint32(20, 1, Endian.little);
  b.add(hdr.buffer.asUint8List());
  b.add(Uint8List(l.satGap));

  final sat = Uint8List(l.satSz)..setRange(4, 11, 'NILESAT'.codeUnits);
  b.add(sat);
  for (final (freq, pol) in [(11747, 1), (12034, 0)]) {
    final tp = ByteData(l.tpSz);
    tp.setUint16(l.tpFreq, freq, Endian.little);
    tp.setUint16(l.tpSr, 27500, Endian.little);
    tp.setUint16(l.tpSat, 0, Endian.little);
    tp.setUint8(l.tpPol, pol);
    b.add(tp.buffer.asUint8List());
  }
  for (var k = 0; k < names.length; k++) {
    final ch = Uint8List(l.chSz)..fillRange(0, l.chSz, 0xA5);
    ch.fillRange(l.chNameOff, l.chNameOff + l.chNameLen, 0);
    ch.setRange(l.chNameOff, l.chNameOff + names[k].length, names[k].codeUnits);
    if (l.combo) {
      ch[l.chKindOff - 1] = 0; // flag
      ch[l.chKindOff + 1] = 0x42; // channel number
      ch[l.chKindOff + 2] = 0x42;
    } else {
      ch[0] = 0;
    }
    ch[l.chKindOff] = 1; // TV
    final bd = ByteData.sublistView(ch);
    bd.setUint16(l.chBody, k % 2, Endian.little);
    bd.setUint16(l.chBody + 2, 100 + k, Endian.little);
    bd.setUint16(l.chBody + 12, 0x100, Endian.little);
    b.add(ch);
  }
  return b.toBytes();
}

void main() {
  group('Sunplus db15 layouts', () {
    final parser = SunplusDb15sParser();

    for (final l in SunplusDb15sParser.knownLayouts.where((l) => l.combo || (l.satSz == 36 && l.tpSz == 36))) {
      test('$l: read, unchanged export and rename', () {
        final file = _db15(l, ['Al Jazeera', 'Rotana Cinema', 'CBC']);
        expect(parser.canParse(file), isTrue);
        final db = parser.parse(file, fileName: 'db.bin');
        expect(db.formatMeta['layout'].toString(), l.toString());
        expect(db.tvChannels.map((c) => c.name), ['Al Jazeera', 'Rotana Cinema', 'CBC']);
        expect(db.tvChannels.map((c) => c.sid), [100, 101, 102]);
        expect(db.transponders.map((t) => t.frequencyMhz), [11747, 12034]);
        expect(db.transponders.map((t) => t.polarity), [Polarity.horizontal, Polarity.vertical]);
        expect(parser.export(db), file);

        db.tvChannels.first.name = 'قناة الجزيرة';
        final out = parser.export(db);
        final ch0 = 24 + l.satGap + l.satSz + 2 * l.tpSz;
        final nameEnd = l.chNameOff + 'قناة الجزيرة'.length + 1;
        for (var i = 0; i < out.length; i++) {
          if (i >= ch0 + l.chNameOff && i < ch0 + nameEnd) continue;
          if (l.confirmed && i == ch0 + l.chBody + 10) continue; // "edited name" bit
          expect(out[i], file[i], reason: 'byte $i changed');
        }
        expect(parser.parse(out, fileName: 'db.bin').tvChannels.first.name, 'قناة الجزيرة');
      });
    }

    test('a channel number right after a short name survives a rename', () {
      const l = Db15Layout(36, 36, 92);
      final file = _db15(l, ['A', 'B']);
      const ch0 = 24 + 36 + 2 * 36;
      file[ch0 + 42] = 7; // number in bytes 42-43 (Daki 0x0053 builds)
      file[ch0 + 43] = 1;
      final db = parser.parse(file, fileName: 'db.bin');
      db.tvChannels.first.name = 'Nile Drama HD';
      final out = parser.export(db);
      expect(out.sublist(ch0 + 42, ch0 + 44), [7, 1]);
      expect(out[ch0 + 44 + 10] & 0x20, 0x20, reason: 'edited-name bit in a confirmed layout');
    });

    test('an unknown layout is refused instead of misread', () {
      final file = _db15(const Db15Layout(36, 36, 92), ['A', 'B']);
      final broken = Uint8List.fromList([...file, 1, 2, 3, 4, 5, 6, 7]);
      expect(() => parser.parse(broken, fileName: 'x.bin'), throwsA(isA<FormatException>()));
    });
  });

  group('DVB text', () {
    test('selectors', () {
      expect(DvbText.decode([0x02, ...Iso88596Codec.encode('الجزيرة')]), 'الجزيرة');
      expect(DvbText.decode(utf8.encode('قناة')), 'قناة');
      expect(DvbText.decode([0x15, ...utf8.encode('MBC مصر')]), 'MBC مصر');
      expect(DvbText.decode([0x11, 0x06, 0x45, 0x00, 0x41]), 'مA');
      expect(DvbText.decode([0x05, ...'Show'.codeUnits]), 'Show');
      expect(DvbText.decode([0x86, ...'ON'.codeUnits, 0x87]), 'ON');
      expect(DvbText.decode([0xE9, 0x74, 0xE9]), 'été');
    });
  });

  test('Chmax: unchanged objects are written back exactly; Angle gives the position', () {
    final objs = [
      '{"Type":"index","Ver":1,"Sat":1,"TP":1,"ChTV":2,"CHRadio":0,"FAV":0}',
      '{"Type":"sat","Index":0,"Name":"Nilesat","Angle":3530,"Band":"KU"}',
      '{"Type":"tp","Index":0,"SatIndex":0,"Freq":11747,"SR":27500,"Pol":"H","FEC":"3/4","X":1.50}',
      '{"Type":"ch","TVType":"TV","Index":0,"Name":"A","TPIndex":0,"SID":1,"Lock":false}',
      '{"Type":"ch","TVType":"TV","Index":1,"Name":"B","TPIndex":0,"SID":2,"Lock":false}',
    ];
    final file = Uint8List.fromList(utf8.encode(objs.join()));
    final parser = ChmaxChlParser();
    final db = parser.parse(file, fileName: 'chmax_0.chl');
    expect(db.satellites.single.orbitalPosition, -7.0);
    expect(parser.export(db), file);

    db.tvChannels.first.name = 'قناة أ';
    final out = utf8.decode(parser.export(db));
    expect(out, contains(objs[2]), reason: 'unchanged transponder text kept (1.50)');
    expect(out, contains(objs[4]));
    expect(out, contains('"Name":"قناة أ"'));
  });

  test('SIPDB: renaming a channel touches only its name bytes', () {
    final b = BytesBuilder();
    final hdr = Uint8List(32)..setRange(0, 4, [0x30, 0x00, 0x49, 0x53]);
    hdr.setRange(14, 21, 'SIPSATA'.codeUnits);
    hdr[23] = 1;
    ByteData.sublistView(hdr)
      ..setUint16(24, 1, Endian.little)
      ..setUint16(26, 1, Endian.little);
    b.add(hdr);
    b.add(Uint8List(36)..setRange(4, 11, 'NILESAT'.codeUnits));
    b.add((ByteData(16)..setUint16(0, 11747, Endian.little)).buffer.asUint8List());
    final ch = Uint8List(88)..fillRange(0, 88, 0xA5);
    ch.fillRange(2, 40, 0);
    ch.setRange(2, 12, 'Al Jazeera'.codeUnits);
    ch[30] = 0x5A; // unknown byte after the terminator inside the field
    b.add(ch);
    final file = b.toBytes();
    final parser = SunplusSipdbParser();
    final db = parser.parse(parser.export(parser.parse(file, fileName: 's.bin')), fileName: 's.bin');
    db.tvChannels.single.name = 'MBC';
    final out = parser.export(db);
    const c0 = 32 + 36 + 16;
    expect(out[c0 + 30], 0x5A);
    expect(out.sublist(c0 + 2, c0 + 14), [...'MBC'.codeUnits, ...List.filled(9, 0)]);
    expect(out.sublist(c0 + 40), file.sublist(c0 + 40));
  });

  group('names by level', () {
    const t = Transliterator();

    test('meaning first, then sound', () {
      expect(t.translate('Nile Sport')!.text, 'النيل الرياضية');
      expect(t.translate('Nile Sport')!.meaningful, isTrue);
      expect(t.translate('Watania 2')!.text, 'الوطنية 2');
      expect(t.translate('Al Qahera News')!.text, 'القاهرة الإخبارية');
      expect(t.translate('Rotana Kids')!.text, 'روتانا للأطفال');
      expect(t.translate('RoyaTV')!.text, 'رؤيا تي في');
      expect(t.translate('Koky')!.meaningful, isFalse);
      expect(t.translate('CBC')!.text, 'سي بي سي');
      for (final w in [
        ...Transliterator.meaningWords.values,
        ...Transliterator.arabicWords.values,
        ...Transliterator.soundWords.values,
      ]) {
        expect(Windows1256Codec.decode(Windows1256Codec.encode(w)), w);
        expect(Iso88596Codec.decode(Iso88596Codec.encode(w)), w);
      }
    });

    test('dictionary, then the internet, then meaning, then sound', () {
      final channels = [
        for (final n in ['MBC 2', 'Koky Kids HD', 'Nile Sport', 'Zzyx'])
          Channel(
            originalIndex: 0,
            name: n,
            vpid: 1,
            pcrPid: 1,
            sid: 1,
            pmtPid: 1,
            tpId: 0,
            isRadio: false,
            rawRecord: Uint8List(0),
          ),
      ];
      final db = ReceiverDatabase(
        formatId: 't',
        formatLabel: 't',
        sourceFileName: 't',
        rawFileHeader: Uint8List(0),
        satellites: [],
        transponders: [],
        tvChannels: channels,
        radioChannels: [],
        rawTailSection: Uint8List(0),
      );
      final arabizer = Arabizer(ChannelNameDictionary(version: 1, entries: const [
        ArabicNameEntry(latin: ['MBC'], arabic: ['إم بي سي']),
      ]));
      expect(arabizer.namesToLookUp(channels).toList(), ['Koky Kids', 'Nile Sport', 'Zzyx']);
      final r = arabizer.propose(
        db: db,
        maxLength: 24,
        transliterateUnknown: true,
        onlineNames: {'kokykids': 'كوكي كيدز'},
      );
      expect({
        for (final p in r.proposals) p.oldName: (p.newName, p.source)
      }, {
        'MBC 2': ('إم بي سي 2', ArabizeSource.dictionary),
        'Koky Kids HD': ('كوكي كيدز HD', ArabizeSource.online),
        'Nile Sport': ('النيل الرياضية', ArabizeSource.meaning),
        'Zzyx': (r.proposals.last.newName, ArabizeSource.sound),
      });
    });
  });

  group('online names', () {
    test('only channels with the same name, Arabic label cleaned', () async {
      final calls = <Uri>[];
      final client = MockClient((req) async {
        calls.add(req.url);
        expect(req.headers['User-Agent'], contains('SatMasterEditor'));
        final q = req.url.queryParameters;
        if (q['action'] == 'wbsearchentities') {
          final results = switch (q['search']) {
            'MBC Masr' => [
                {'id': 'Q1', 'label': 'MBC Masr', 'description': 'Egyptian television channel'},
                {'id': 'Q2', 'label': 'MBC Masr', 'description': 'album by someone'},
              ],
            'Koky' => [
                {'id': 'Q3', 'label': 'Kokyland', 'description': 'TV channel'},
              ],
            _ => <Map<String, String>>[],
          };
          return http.Response(jsonEncode({'search': results}), 200);
        }
        expect(q['ids'], 'Q1');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'entities': {
              'Q1': {
                'labels': {
                  'ar': {'value': 'إم بي سي مصر (قناة)'},
                },
              },
            },
          })),
          200,
        );
      });
      final found = await OnlineNameLookup(client: client).lookup(['MBC Masr', 'Koky', 'Nothing Here']);
      expect(found, {'mbcmasr': 'إم بي سي مصر'});
      expect(calls.length, 4); // 3 searches + 1 label request
    });

    test('offline: returns what it has, never throws', () async {
      final client = MockClient((_) async => throw http.ClientException('offline'));
      expect(await OnlineNameLookup(client: client).lookup(['A1', 'B2', 'C3']), isEmpty);
    });

    test('labels the receivers cannot store are rejected', () {
      expect(OnlineNameLookup.cleanArabicName('قناة ١٢'), 'قناة 12');
      expect(OnlineNameLookup.cleanArabicName('Al Jazeera'), isNull);
      expect(OnlineNameLookup.cleanArabicName('شبکه'), isNull); // Persian letter
    });
  });
}
