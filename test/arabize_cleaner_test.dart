import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/arabize/arabizer.dart';
import 'package:sat_master_editor/core/cleaner/channel_cleaner.dart';
import 'package:sat_master_editor/core/codecs/arabic_codecs.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/plugins/chmax/chmax_chl_parser.dart';

Map<String, dynamic> _asset(String name) =>
    jsonDecode(File('assets/data/$name').readAsStringSync()) as Map<String, dynamic>;

Channel _ch(String name, {int tpId = 0, bool radio = false, int index = 0}) => Channel(
      originalIndex: index,
      name: name,
      vpid: 0,
      pcrPid: 0,
      sid: index,
      pmtPid: 0,
      tpId: tpId,
      isRadio: radio,
      rawRecord: Uint8List(0),
    );

void main() {
  final dict = ChannelNameDictionary.fromJson(_asset('channel_names_ar.json'));
  final arabizer = Arabizer(dict);

  group('Arabic names dictionary', () {
    test('every Latin spelling belongs to one channel only', () {
      final seen = <String, String>{};
      for (final e in dict.entries) {
        for (final l in e.latin) {
          final key = ChannelNameDictionary.latinKey(l);
          final owner = e.arabic.first;
          expect(seen[key] == null || seen[key] == owner, isTrue,
              reason: '"$l" is used by "${seen[key]}" and "$owner"');
          seen[key] = owner;
        }
      }
    });

    test('every Arabic name fits 32 characters and both receiver codepages', () {
      for (final e in dict.entries) {
        for (final a in e.arabic) {
          expect(a.length, lessThanOrEqualTo(32), reason: a);
          expect(Windows1256Codec.decode(Windows1256Codec.encode(a)), a, reason: 'Windows-1256: $a');
          expect(Iso88596Codec.decode(Iso88596Codec.encode(a)), a, reason: 'ISO-8859-6: $a');
        }
      }
    });
  });

  group('Arabizer', () {
    test('picks the longest name that fits the chosen length', () {
      expect(arabizer.arabicNameFor('Al Jazeera HD', 32), 'قناة الجزيرة الإخبارية HD');
      expect(arabizer.arabicNameFor('Al Jazeera HD', 20), 'قناة الجزيرة HD');
      expect(arabizer.arabicNameFor('AL-JAZEERA', 12), 'قناة الجزيرة');
      expect(arabizer.arabicNameFor('Al Jazeera HD', 8), 'الجزيرة');
    });

    test('handles numbered channels and leaves unknown ones alone', () {
      expect(arabizer.arabicNameFor('SSC 3 HD', 32), 'إس إس سي الرياضية 3 HD');
      expect(arabizer.arabicNameFor('beIN Sports 2', 14), 'بي إن سبورت 2');
      expect(arabizer.arabicNameFor('MBC 1', 32), 'قناة إم بي سي 1');
      // MBC entries already end in a number: no "MBC 1 7".
      expect(arabizer.arabicNameFor('MBC 7', 32), isNull);
      expect(arabizer.arabicNameFor('Some Unknown Channel', 32), isNull);
    });

    test('lengthens or shortens names that are already Arabic', () {
      expect(arabizer.arabicNameFor('الجزيره', 32), 'قناة الجزيرة الإخبارية');
      expect(arabizer.arabicNameFor('قناة الجزيرة الإخبارية', 10), 'الجزيرة');
    });

    test('limits the work to the chosen satellites', () {
      final chl = [
        {'Type': 'index', 'Ver': 1, 'Sat': 2, 'TP': 2, 'ChTV': 2, 'CHRadio': 0, 'FAV': 0},
        {'Type': 'sat', 'Index': 0, 'Name': 'Nilesat', 'Angle': 70},
        {'Type': 'sat', 'Index': 1, 'Name': 'Arabsat', 'Angle': 260},
        {'Type': 'tp', 'Index': 0, 'SatIndex': 0, 'Freq': 11747, 'SR': 27500, 'Pol': 'H'},
        {'Type': 'tp', 'Index': 1, 'SatIndex': 1, 'Freq': 12034, 'SR': 27500, 'Pol': 'V'},
        {'Type': 'ch', 'TVType': 'TV', 'Index': 0, 'TPIndex': 0, 'SID': 1, 'Name': 'Al Jazeera'},
        {'Type': 'ch', 'TVType': 'TV', 'Index': 1, 'TPIndex': 1, 'SID': 2, 'Name': 'Rotana Cinema'},
      ].map(jsonEncode).join();
      final db = ChmaxChlParser().parse(Uint8List.fromList(utf8.encode(chl)), fileName: 'a.chl');

      final onlyArabsat = arabizer.propose(db: db, maxLength: 20, satelliteIds: {1});
      expect(onlyArabsat.proposals.map((p) => p.newName), ['قناة روتانا سينما']);

      final all = arabizer.propose(db: db, maxLength: 20);
      expect(all.proposals.length, 2);
      expect(db.tvChannels.first.name, 'Al Jazeera', reason: 'propose() changes nothing');
    });
  });

  group('ChannelCleaner', () {
    final cleaner = ChannelCleaner.fromJson(_asset('channel_filters.json'));
    CleanReason? reason(String name) => cleaner.classify(_ch(name))?.reason;

    test('finds test and nameless channels', () {
      for (final n in ['TEST', 'Test 1', 'tst2', 'تجريبي', '', '-----', '1234', 'CH 12', 'Service 5']) {
        expect(reason(n), CleanReason.test, reason: '"$n"');
      }
    });

    test('finds adult channels', () {
      for (final n in [
        'XXX Hot',
        'Babestation 24',
        'Brazzers TV',
        'Red Light HD',
        'Redlight',
        'Playboy TV',
        'Blue Hustler',
        'Dorcel TV',
        'Private 18+'
      ]) {
        expect(reason(n), CleanReason.adult, reason: '"$n"');
      }
    });

    test('keeps normal channels', () {
      for (final n in [
        'Al Jazeera',
        'MBC 1',
        'Nile Sport',
        'Rotana Cinema',
        'الجزيرة',
        'Spacetoon',
        'Essex TV',
        'Contest Channel',
        'SSC 1 HD',
        'Saudi Quran'
      ]) {
        expect(reason(n), isNull, reason: '"$n"');
      }
    });
  });
}
