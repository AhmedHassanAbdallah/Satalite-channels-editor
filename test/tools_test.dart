import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/arabize/arabizer.dart';
import 'package:sat_master_editor/core/categories/channel_categories.dart';
import 'package:sat_master_editor/core/codecs/arabic_codecs.dart';
import 'package:sat_master_editor/core/engine/list_matcher.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/core/names/name_styler.dart';
import 'package:sat_master_editor/core/sync/transponder_tables.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_db15s_parser.dart';

/// Standard 36/36/92 db15 file with the given channels (name, tp, sid).
Uint8List _db15(List<(String, int, int)> channels, {List<int> freqs = const [11747, 12034]}) {
  final b = BytesBuilder();
  final h = ByteData(24);
  'db15'.codeUnits.asMap().forEach((i, c) => h.setUint8(i, c));
  h.setUint32(8, freqs.length, Endian.little);
  h.setUint32(12, channels.length, Endian.little);
  h.setUint32(20, 1, Endian.little);
  b.add(h.buffer.asUint8List());
  final sat = Uint8List(36)..setRange(4, 11, 'NILESAT'.codeUnits);
  sat[0] = 0x10;
  ByteData.sublistView(sat).setUint16(24, 70, Endian.little);
  b.add(sat);
  for (var i = 0; i < freqs.length; i++) {
    final tp = ByteData(36);
    tp.setUint8(0, 0x41); // name byte
    tp.setUint16(16, freqs[i], Endian.little);
    tp.setUint16(18, 27500, Endian.little);
    tp.setUint16(22, 100 + i, Endian.little); // id
    tp.setUint8(24, i.isEven ? 1 : 0);
    b.add(tp.buffer.asUint8List());
  }
  for (final (name, tp, sid) in channels) {
    final c = Uint8List(92)..fillRange(56, 92, 0x5A);
    c[1] = 1;
    c.setRange(2, 2 + name.length, name.codeUnits);
    ByteData.sublistView(c)
      ..setUint16(44, tp, Endian.little)
      ..setUint16(46, sid, Endian.little);
    b.add(c);
  }
  return b.toBytes();
}

Channel _ch(String name) => Channel(
      originalIndex: 0,
      name: name,
      vpid: 0,
      pcrPid: 0,
      sid: 0,
      pmtPid: 0,
      tpId: 0,
      isRadio: false,
      rawRecord: Uint8List(0),
      favoriteMask: 0,
    );

void main() {
  group('Arabic elongation and clean-up', () {
    test('spreads tatweel between joining letters up to the target', () {
      final out = NameStyler.elongate('الجزيرة', 14);
      expect(out.length, 14);
      expect(NameStyler.removeElongation(out), 'الجزيرة');
      expect(out.startsWith('ال'), isTrue, reason: 'alef never takes a tatweel after it');
      expect(Windows1256Codec.decode(Windows1256Codec.encode(out)), out);
      expect(Iso88596Codec.decode(Iso88596Codec.encode(out)), out);
    });

    test('leaves Latin and long names alone, respects the maximum', () {
      expect(NameStyler.elongate('MBC 1', 20), 'MBC 1');
      expect(NameStyler.elongate('قناة', 99, max: 10).length, 10);
      expect(NameStyler.elongate('ســمــا', 2), 'سما');
    });

    test('clean-up fixes spaces, Persian letters and capitals', () {
      expect(NameStyler.clean('  ROTANA   CINEMA\u0001 '), 'Rotana Cinema');
      expect(NameStyler.clean('MBC MASR'), 'MBC Masr');
      expect(NameStyler.clean('کرتون ی'), 'كرتون ي');
    });
  });

  group('categories', () {
    test('recognise channels in Arabic and English', () {
      expect(ChannelCategories.of('Al Jazeera News')?.id, 'news');
      expect(ChannelCategories.of('بي ان سبورت 1')?.id, 'sports');
      expect(ChannelCategories.of('Spacetoon')?.id, 'kids');
      expect(ChannelCategories.of('المجـــد قـــــران')?.id, 'quran');
      expect(ChannelCategories.of('Random TV'), isNull);
    });

    test('sorting groups by category and keeps the rest in order', () {
      final list = [_ch('Random A'), _ch('beIN Sports'), _ch('Al Arabiya'), _ch('Random B'), _ch('Al Jazeera')];
      final n = ChannelCategories.sort(list, ['news', 'sports']);
      expect(n, 3);
      expect(list.map((c) => c.name), ['Al Arabiya', 'Al Jazeera', 'beIN Sports', 'Random A', 'Random B']);
    });

    test('automatic favourites are written to the Sunplus favourite byte only', () {
      final parser = SunplusDb15sParser();
      final file = _db15([('Al Jazeera', 0, 1), ('Spacetoon', 0, 2), ('Random', 0, 3)]);
      final db = parser.parse(file, fileName: 'x.bin');
      expect(assignFavoritesByCategory(db.tvChannels), 2);
      final out = parser.export(db);
      final ch0 = 24 + 36 + 72;
      expect(out[ch0 + 52], 1); // news
      expect(out[ch0 + 92 + 52], 16); // kids
      var diff = 0;
      for (var i = 0; i < out.length; i++) {
        if (out[i] != file[i]) diff++;
      }
      expect(diff, 2);
    });
  });

  group('follow another file', () {
    final parser = SunplusDb15sParser();

    test('orders by service id + frequency, then by name across languages', () {
      final target = parser.parse(
        _db15([('MBC 1', 0, 10), ('Al Jazeera', 1, 20), ('Nile TV', 0, 30), ('Extra', 1, 40)]),
        fileName: 't.bin',
      );
      final reference = parser.parse(
        _db15([('Nile', 0, 30), ('Other', 1, 99), ('MBC', 0, 10)]),
        fileName: 'r.bin',
      );
      final dict = ChannelNameDictionary(version: 1, entries: const [
        ArabicNameEntry(latin: ['Al Jazeera'], arabic: ['الجزيرة']),
      ]);
      final arabicRef = parser.parse(_db15([('Al Jazeera', 1, 77)]), fileName: 'a.bin');
      arabicRef.tvChannels.single.name = 'الجزيرة';

      final r = ListMatcher(dictionary: dict).apply(target, reference, copyNames: true);
      expect(target.tvChannels.map((c) => c.name), ['Nile', 'MBC', 'Al Jazeera', 'Extra']);
      expect(r.matched, 2);
      expect(r.renamed, 2);
      expect(r.unmatched, 2);

      final r2 = ListMatcher(dictionary: dict).apply(target, arabicRef);
      expect(target.tvChannels.first.name, 'Al Jazeera');
      expect(r2.matched, 1);
    });
  });

  group('transponders', () {
    test('scan tables, old lines and pasted text', () {
      const table = '''
# Nilesat
[CHANNEL]
	DELIVERY_SYSTEM = DVBS2
	FREQUENCY = 11747000
	POLARIZATION = HORIZONTAL
	SYMBOL_RATE = 27500000
	INNER_FEC = 5/6

[CHANNEL]
	FREQUENCY = 12034000
	POLARIZATION = VERTICAL
	SYMBOL_RATE = 27500000
''';
      final t = TransponderTables.parseScanTable(table);
      expect(t.map((x) => '${x.frequencyMhz}${x.polarityLabel}${x.symbolRate}'), ['11747H27500', '12034V27500']);
      expect(TransponderTables.parseScanTable('S 10971000 H 27500000 3/4').single.frequencyMhz, 10971);
      final free = TransponderTables.parseFreeText('11747 H 27500\n12034,V,27500\n11900 27500 v\nhello');
      expect(free.length, 3);
      expect(free.last.polarity, Polarity.vertical);
      expect(TransponderTables.filesFor(['Nilesat-7.0W', 'Eutelsat-7.0E', 'Arabsat-26.0E', 'Badr-26.2E'], 26.0),
          ['Arabsat-26.0E']);
      expect(TransponderTables.filesFor(['Badr-26.2E'], 26.0), ['Badr-26.2E']);
    });

    test('missing ones are added to a Sunplus file at verified offsets', () {
      final parser = SunplusDb15sParser();
      final file = _db15([('A', 0, 1)]);
      final db = parser.parse(file, fileName: 'x.bin');
      final table = TransponderTables.parseFreeText('11747 H 27500\n11785 V 27500\n12034 V 27500');
      final missing = TransponderTables.missing(db, {0}, table);
      expect(missing.single.frequencyMhz, 11785);
      parser.addTransponder(db, 0, 11785, 27500, Polarity.vertical);
      final out = parser.export(db);
      expect(out.length, file.length + 36);
      final again = parser.parse(out, fileName: 'x.bin');
      final added = again.transponders.last;
      expect([added.frequencyMhz, added.symbolRate, added.polarity, added.satId], [11785, 27500, Polarity.vertical, 0]);
      expect(ByteData.sublistView(added.rawRecord).getUint16(22, Endian.little), 102, reason: 'next id');
      expect(added.rawRecord[0], 0, reason: 'name field cleared');
      expect(again.tvChannels.single.name, 'A');
    });
  });
}
