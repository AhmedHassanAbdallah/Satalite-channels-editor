import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/library/daily_check.dart';
import 'package:sat_master_editor/core/library/receiver_catalog.dart';
import 'package:sat_master_editor/ui/receivers_view.dart';

final _json = jsonEncode({
  'version': 1,
  'receivers': [
    {
      'id': 1,
      'name': 'استرا 9900U HD MINI',
      'chips': ['معالج Sunplus 1506HV', '+ 261'],
      'files': [
        {'id': 10},
        {'id': 11, 'tag': 'chip'},
      ],
    },
    {
      'id': 2,
      'name': 'كيوماكس H2 XRD PLUS',
      'chips': ['معالج GX 6605S'],
      'files': [
        {'id': 11},
        {'id': 12, 'tag': 'flash'},
      ],
    },
  ],
  'files': [
    {
      'id': 10,
      'path': 'files/10/10.bin',
      'name': '10.bin',
      'size': 100,
      'sha256': 'a',
      'sats': 'nilesat',
      'language': 'ar',
      'religion': 'islamic',
      'author': 'أحمد',
      'date': '2026-12-01',
      'editable': true,
      'format': 'Sunplus db15 (.bin)',
      'tv': 800,
      'radio': 90,
    },
    {
      'id': 11,
      'path': 'files/11/GX6605H_DatabaseV66.05_1.sdx',
      'name': 'GX6605H_DatabaseV66.05_1.sdx',
      'size': 200,
      'sha256': 'b',
      'sats': 'motor',
      'language': 'en',
      'religion': 'christian',
      'editable': true,
    },
    {
      'id': 12,
      'path': 'files/12/12.bin',
      'name': '12.bin',
      'size': 4194304,
      'sha256': 'c',
      'sats': 'nilesat',
      'language': 'ar',
      'religion': 'none',
      'editable': false,
      'format': 'نسخة فلاش كاملة',
    },
  ],
});

void main() {
  notices();

  test('catalog: files of a receiver, titles, search', () {
    final data = ReceiverCatalogData.parse(_json);
    final astra = data.receivers.first;
    expect(data.filesOf(astra).map((f) => f.id), [10, 11]);
    expect(data.files[10]!.title, 'نايل سات • عربي • إسلامي');
    expect(data.files[12]!.title, 'نايل سات • عربي');
    expect(astra.files[1].note, isNotNull);
    expect(data.files[11]!.url.toString(), endsWith('/receiver_files/files/11/GX6605H_DatabaseV66.05_1.sdx'));

    expect(data.search('').length, 2);
    expect(data.search('استرا').single.id, 1);
    expect(data.search('gx 6605').single.id, 2);
    expect(data.search('كيو ماكس').single.id, 2, reason: 'each word is looked for on its own');
    expect(data.search('سامسونج'), isEmpty);
    expect(data.search('كيوماكس').single.id, 2);
  });

  test('catalog files take part in "new file" notices once, named with their receivers', () {
    final ready = ReceiverCatalogData.parse(_json).asReadyFiles();
    expect(ready.length, 3);
    final shared = ready.firstWhere((f) => f.sha == 'b');
    expect(shared.group, 'استرا 9900U HD MINI و1 ريسيفر تاني');
    expect(shared.key, startsWith('receiver_files/files/11/'));
    final (fresh, _) = DailyCheck.decide(ready, [ready.first.key], null);
    expect(fresh.length, 2);
    expect(DailyCheck.message([shared]).$2, contains('استرا'));
  });

  testWidgets('browse receivers, open one and filter its files', (tester) async {
    final data = ReceiverCatalogData.parse(_json);
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: ReceiversBrowser(data: data, catalog: ReceiverCatalog(), newKeys: const {})),
      ),
    ));
    expect(find.text('استرا 9900U HD MINI'), findsOneWidget);
    expect(find.text('كيوماكس H2 XRD PLUS'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '6605');
    await tester.pump();
    expect(find.text('استرا 9900U HD MINI'), findsNothing);
    expect(find.textContaining('1 منهم بيتعدّل'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.widgetWithText(ChoiceChip, 'GX'));
    await tester.pump();
    expect(find.text('استرا 9900U HD MINI'), findsNothing);
    expect(find.text('كيوماكس H2 XRD PLUS'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'كل المعالجات'));
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'استرا');
    await tester.pump();
    await tester.tap(find.text('استرا 9900U HD MINI'));
    await tester.pumpAndSettle();
    expect(find.text('الملفات (2) • الأحدث الأول'), findsOneWidget);
    expect(find.text('نايل سات • عربي • إسلامي'), findsOneWidget);
    expect(find.textContaining('800 تلفزيون'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'إنجليزي'));
    await tester.pump();
    expect(find.text('الملفات (1) • الأحدث الأول'), findsOneWidget);
    expect(find.text('موتور (أقمار كتير) • إنجليزي • مسيحي'), findsOneWidget);
  });
}

void notices() {
  final data = ReceiverCatalogData.parse(_json);

  test('family from the processor chip, newest files first', () {
    expect(data.receivers.map((r) => r.family), ['Sunplus', 'GX']);
    expect(data.search('', family: 'GX').single.id, 2);
    expect(data.receivers.first.mainChips, ['معالج Sunplus 1506HV']);
    expect(data.families, ['Sunplus', 'GX']);
    expect(data.newestFirst(data.receivers.first).first.id, 10, reason: 'the only dated file');
  });

  test('downloads are checked by size and SHA-256', () {
    final bytes = Uint8List.fromList([1, 2, 3]);
    final f = ReceiverFile(
      id: 1,
      path: 'files/1/1.bin',
      name: '1.bin',
      size: 3,
      sha: sha256.convert(bytes).toString(),
    );
    expect(ReceiverCatalog.verify(f, bytes), bytes);
    expect(() => ReceiverCatalog.verify(f, Uint8List.fromList([1, 2, 4])), throwsFormatException);
    expect(() => ReceiverCatalog.verify(f, Uint8List.fromList([1, 2])), throwsFormatException);
  });

  test('changes since the last visit: new files, new receivers, removed or replaced', () {
    final first = ReceiverCatalogDiff.compare(data, null);
    expect(first.seeded, isFalse);
    expect(first.current, {'1:10:a', '1:11:b', '2:11:b', '2:12:c'});

    final d = ReceiverCatalogDiff.compare(data, {'1:10:a', '1:11:old', '3:99:z'});
    expect(d.newKeys, {'1:11:b', '2:11:b', '2:12:c'});
    expect(d.newReceivers, 1);
    expect(d.removed, 2);
    expect(d.summary(), 'ملفات ريسيفرات جديدة: 3\nريسيفرات جديدة: 1\nملفات اتشالت أو اتبدلت: 2');
    expect(d.newest(data, max: 2).length, 2);
    expect(ReceiverCatalogDiff.compare(data, first.current).changed, isFalse);
  });

  test('start-up notice: first run records, then changes are told once a day', () async {
    SharedPreferences.setMockInitialValues({});
    ReceiverCatalogNotice.pending.value = null;
    var body = _json;
    final catalog = ReceiverCatalog(client: MockClient((_) async => http.Response.bytes(utf8.encode(body), 200)));
    final day = DateTime(2026, 12, 5);

    await ReceiverCatalogNotice.check(catalog: catalog, now: day);
    expect(ReceiverCatalogNotice.pending.value, isNull, reason: 'first run only records');

    final j = jsonDecode(_json) as Map<String, dynamic>;
    (j['files'] as List).first['sha256'] = 'a2';
    body = jsonEncode(j);
    await ReceiverCatalogNotice.check(catalog: catalog, now: day);
    final (diff, _) = ReceiverCatalogNotice.pending.value!;
    expect((diff.newFiles, diff.removed), (1, 1));

    ReceiverCatalogNotice.pending.value = null;
    await ReceiverCatalogNotice.check(catalog: catalog, now: day);
    expect(ReceiverCatalogNotice.pending.value, isNull, reason: 'once a day');
    await ReceiverCatalogNotice.check(catalog: catalog, now: day.add(const Duration(days: 1)));
    expect(ReceiverCatalogNotice.pending.value, isNotNull, reason: '"later" asks again the next day');

    await ReceiverCatalogNotice.markSeen(ReceiverCatalogData.parse(body));
    await ReceiverCatalogNotice.check(catalog: catalog, now: day.add(const Duration(days: 2)));
    expect(ReceiverCatalogNotice.pending.value, isNull, reason: 'seen in the ready files tab');
  });
}
