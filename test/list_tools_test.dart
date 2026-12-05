import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/arabize/arabizer.dart';
import 'package:sat_master_editor/core/cleaner/channel_cleaner.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/core/tools/learned_names.dart';
import 'package:sat_master_editor/core/tools/list_tools.dart';
import 'package:sat_master_editor/core/tools/monthly_update.dart';

Channel _ch(String name, {int sid = 0, int tp = 0, bool? scr, int? fav}) => Channel(
      originalIndex: 0,
      name: name,
      vpid: 0,
      pcrPid: 0,
      sid: sid,
      pmtPid: 0,
      tpId: tp,
      isRadio: false,
      rawRecord: Uint8List(0),
      scrambled: scr,
      favoriteMask: fav,
    );

ReceiverDatabase _db(List<Channel> tv) => ReceiverDatabase(
      formatId: 't',
      formatLabel: 't',
      sourceFileName: 't',
      rawFileHeader: Uint8List(0),
      satellites: [Satellite(id: 0, name: 'Nilesat', rawBytes: Uint8List(0))],
      transponders: [
        Transponder(
            id: 0,
            satId: 0,
            frequencyMhz: 11747,
            symbolRate: 27500,
            polarity: Polarity.horizontal,
            flags: 0,
            rawRecord: Uint8List(0)),
        Transponder(
            id: 1,
            satId: 0,
            frequencyMhz: 11766,
            symbolRate: 27500,
            polarity: Polarity.vertical,
            flags: 0,
            rawRecord: Uint8List(0)),
      ],
      tvChannels: tv,
      radioChannels: [],
      rawTailSection: Uint8List(0),
    );

void main() {
  test('duplicates: same SID on the same transponder, the first one stays', () {
    final a = _ch('Al Jazeera', sid: 1), b = _ch('الجزيرة', sid: 1), c = _ch('Al Jazeera', sid: 1, tp: 1);
    final d = _ch('No SID'), e = _ch('no  sid');
    final db = _db([a, b, c, d, e]);
    expect(ListTools.duplicates(db, db.tvChannels), [b, e]);
  });

  test('sort by name: Arabic first, then Latin, numbers by value', () {
    final list = [_ch('SSC 10'), _ch('زي'), _ch('SSC 2'), _ch('أبو ظبي'), _ch('123'), _ch('Al Hayah')];
    ListTools.sortByName(list);
    expect(list.map((c) => c.name), ['أبو ظبي', 'زي', 'Al Hayah', 'SSC 2', 'SSC 10', '123']);
  });

  test('scrambled and favourites', () {
    final list = [_ch('a', scr: true, fav: 3), _ch('b', scr: false, fav: 0), _ch('c')];
    expect(ListTools.scrambled(list).map((c) => c.name), ['a']);
    expect(ListTools.knowsScrambled(_db(list)), isTrue);
    expect(ListTools.clearFavorites(list), 1);
    expect(list.first.favoriteMask, 0);
  });

  test('learned names come before the dictionary', () {
    final dict = ChannelNameDictionary.fromJson({
      'channels': [
        {
          'en': ['Koky'],
          'ar': ['كوكي'],
        }
      ]
    });
    final db = _db([_ch('Koky')]);
    final r = Arabizer(dict).propose(
      db: db,
      maxLength: 20,
      learnedNames: {ChannelNameDictionary.latinKey('Koky'): 'كوكي كيدز'},
    );
    expect(r.proposals.single.newName, 'كوكي كيدز');
    expect(r.proposals.single.source, ArabizeSource.learned);
  });

  test('a rename by hand wins over the dictionary for Latin and Arabic names', () {
    final dict = ChannelNameDictionary.fromJson({
      'channels': [
        {
          'en': ['Al Jazeera', 'Aljazeera'],
          'ar': ['الجزيرة', 'الجزيرة الإخبارية'],
        },
        {
          'en': ['Koky'],
          'ar': ['كوكي'],
        },
      ]
    });
    // The user renamed the dictionary's Arabic name in one file ...
    final learned = {
      for (final k in LearnedNames.learnKeys('الجزيرة الإخبارية', 'قناة الجزيرة', dictionary: dict)) k: 'قناة الجزيرة',
      // ... and a Latin name in another.
      for (final k in LearnedNames.learnKeys('Koky', 'كوكي كيدز', dictionary: dict)) k: 'كوكي كيدز',
    };
    expect(LearnedNames.learnKeys('Koky', 'Koky Kids'), isEmpty, reason: 'only Arabic names are learned');

    final db = _db([
      _ch('Aljazeera'), // another spelling: dictionary → the user's name
      _ch('الجزيرة الاخباريه'), // the old Arabic name in another file
      _ch('قناة الجزيرة'), // already the user's name: left alone
      _ch('كوكي'), // the dictionary's name for Koky
      _ch('KOKY'),
    ]);
    final r = Arabizer(dict).propose(db: db, maxLength: 20, learnedNames: learned);
    expect({
      for (final p in r.proposals) p.oldName: p.newName
    }, {
      'Aljazeera': 'قناة الجزيرة',
      'الجزيرة الاخباريه': 'قناة الجزيرة',
      'كوكي': 'كوكي كيدز',
      'KOKY': 'كوكي كيدز',
    });
    expect(r.proposals.every((p) => p.source == ArabizeSource.learned), isTrue);
    expect(r.unchanged, 1);
  });

  test('arabize keeps tatweel the user added to a dictionary name', () {
    final dict = ChannelNameDictionary.fromJson({
      'channels': [
        {
          'en': ['Al Jazeera'],
          'ar': ['الجزيرة'],
        }
      ]
    });
    final r = Arabizer(dict).propose(db: _db([_ch('الجـــزيرة')]), maxLength: 20);
    expect(r.proposals, isEmpty);
    expect(r.unchanged, 1);
  });

  test('monthly routine: remove, arabize from the dictionary only, sort', () {
    final dict = ChannelNameDictionary.fromJson({
      'channels': [
        {
          'en': ['Al Jazeera'],
          'ar': ['الجزيرة'],
        }
      ]
    });
    final cleaner = ChannelCleaner.fromJson({
      'test_words': ['test'],
      'adult_words': ['xxx'],
    });
    final db = _db([_ch('Zed Koky'), _ch('Al Jazeera'), _ch('Test 1'), _ch('XXX hot')]);
    final r = MonthlyUpdate.apply(
      db,
      MonthlyRecipe(sort: MonthlySort.byName),
      maxChars: 20,
      dictionary: dict,
      cleaner: cleaner,
    );
    expect(r.removed, 2);
    expect(r.arabized, 1);
    // "Zed Koky" is not guessed; Arabic names come first.
    expect(db.tvChannels.map((c) => c.name), ['الجزيرة', 'Zed Koky']);
  });
}
