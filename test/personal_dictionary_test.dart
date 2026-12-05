import 'dart:typed_data';

import 'package:arzoqi_sat/core/arabize/arabizer.dart';
import 'package:arzoqi_sat/core/models/receiver_database.dart';
import 'package:arzoqi_sat/core/satellites/satellite_groups.dart';
import 'package:arzoqi_sat/core/tools/learned_names.dart';
import 'package:arzoqi_sat/ui/arabize_screen.dart';
import 'package:arzoqi_sat/ui/learned_names_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Channel _ch(String name) => Channel(
      originalIndex: 0,
      name: name,
      vpid: 0x100,
      pcrPid: 0,
      sid: name.length,
      pmtPid: 0,
      tpId: 0,
      isRadio: false,
      rawRecord: Uint8List(0),
    );

ReceiverDatabase _db(List<String> names) => ReceiverDatabase(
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
      ],
      tvChannels: [for (final n in names) _ch(n)],
      radioChannels: [],
      rawTailSection: Uint8List(0),
    );

/// learn() saves once the names are loaded; let that finish.
Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

Future<void> _wait(WidgetTester t, Finder f) async {
  for (var i = 0; i < 50 && f.evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 50));
  }
  expect(f, findsWidgets);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LearnedNames.instance.clear();
  });

  test('the personal dictionary lists, changes and forgets the names', () async {
    expect(LearnedNames.instance.learn('Koky Kids', 'كوكي كيدز'), isTrue);
    await _settle();
    var entries = LearnedNames.instance.entries;
    expect(entries.map((e) => e.arabic), ['كوكي كيدز']);
    expect(entries.single.names, ['Koky Kids'], reason: 'shown as it was written, not as its key');

    expect(await LearnedNames.instance.change('كوكي كيدز', 'كوكي للأطفال'), isTrue);
    expect(LearnedNames.instance.lookup('KOKY  kids'), 'كوكي للأطفال');
    expect(LearnedNames.instance.lookup('كوكي كيدز'), isNull, reason: 'the old choice is gone');
    expect(LearnedNames.instance.lookup('كوكي للأطفال'), 'كوكي للأطفال');
    expect(await LearnedNames.instance.change('كوكي للأطفال', 'Koky'), isFalse, reason: 'Arabic names only');

    // A new file: the user's name comes first.
    final report = Arabizer(ChannelNameDictionary.fromJson(const {'channels': []})).propose(
      db: _db(['Koky Kids']),
      maxLength: 24,
      learnedNames: LearnedNames.instance.map,
    );
    expect(report.proposals.single.newName, 'كوكي للأطفال');
    expect(report.proposals.single.source, ArabizeSource.learned);

    await LearnedNames.instance.remove('كوكي للأطفال');
    entries = LearnedNames.instance.entries;
    expect(entries, isEmpty);
    expect(LearnedNames.instance.lookup('Koky Kids'), isNull);
  });

  testWidgets('a name edited on the review goes to every copy and to the dictionary', (t) async {
    t.view.physicalSize = const Size(800, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final db = _db(['Sada El Balad', 'Sada El Balad', 'Al Jazeera']);
    await t.pumpWidget(MaterialApp(
      home: ArabizeScreen(db: db, formatMaxChars: 30, grouping: SatelliteGrouping.build(db)),
    ));
    await _wait(t, find.text('اعرض الأسماء المقترحة'));
    await t.tap(find.text('اعرض الأسماء المقترحة'));
    await _wait(t, find.byTooltip('عدّل الاسم'));
    final before = t.widgetList(find.byTooltip('عدّل الاسم')).length;

    expect(before, 3);
    // The first proposal is the first "Sada El Balad".
    await t.tap(find.byTooltip('عدّل الاسم').first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'صدى البلد الجديدة');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    await t.runAsync(_settle);

    expect(LearnedNames.instance.lookup('Sada El Balad'), 'صدى البلد الجديدة');
    expect(LearnedNames.instance.lookup('Sada Elbalad'), 'صدى البلد الجديدة', reason: 'its other spellings too');
    expect(find.text('صدى البلد الجديدة'), findsNWidgets(2), reason: 'both copies of the channel take it');

    await t.tap(find.textContaining('طبّق على'));
    await t.pumpAndSettle();
    expect(db.tvChannels.where((c) => c.name == 'صدى البلد الجديدة').length, 2);
  });

  testWidgets('the personal dictionary screen edits and deletes a name', (t) async {
    LearnedNames.instance.learn('Sada El Balad', 'صدى البلد');
    await t.runAsync(_settle);
    await t.pumpWidget(const MaterialApp(home: LearnedNamesScreen()));
    await _wait(t, find.text('صدى البلد'));
    expect(find.text('Sada El Balad'), findsOneWidget);

    await t.tap(find.byTooltip('عدّل'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'قناة صدى البلد');
    await t.tap(find.text('حفظ'));
    await t.pumpAndSettle();
    await t.runAsync(_settle);
    await _wait(t, find.text('قناة صدى البلد'));
    expect(LearnedNames.instance.lookup('Sada El Balad'), 'قناة صدى البلد');

    await t.tap(find.byTooltip('شيل'));
    await _wait(t, find.text('قاموسك لسه فاضي'));
    expect(LearnedNames.instance.lookup('Sada El Balad'), isNull);
  });
}
