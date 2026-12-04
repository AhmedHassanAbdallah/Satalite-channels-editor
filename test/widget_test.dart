import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/main.dart';
import 'package:sat_master_editor/plugins/chmax/chmax_chl_parser.dart';
import 'package:sat_master_editor/ui/channel_editor_screen.dart';
import 'package:sat_master_editor/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

ReceiverDatabase _db(List<String> names) => ReceiverDatabase(
      formatId: 'chmax_chl_json',
      formatLabel: 'Chmax',
      sourceFileName: 'list.chl',
      rawFileHeader: Uint8List(0),
      satellites: [Satellite(id: 0, name: 'Nilesat', rawBytes: Uint8List(0))],
      transponders: [],
      tvChannels: [
        for (final n in names)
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
      ],
      radioChannels: [],
      rawTailSection: Uint8List(0),
    );

Future<void> _pumpEditor(WidgetTester tester, ReceiverDatabase db) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: AppTheme.light(),
    home: ChannelEditorScreen(plugin: ChmaxChlParser(), db: db),
  ));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('home shows the open button, tabs and supported receivers', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SatMasterEditorApp());
    await tester.pump();

    expect(find.text('سات ماستر'), findsOneWidget);
    expect(find.text('افتح ملف القنوات'), findsOneWidget);
    expect(find.text('الأجهزة المدعومة'), findsOneWidget);
    expect(find.text('توين Twin'), findsOneWidget);
    for (final tab in ['الرئيسية', 'ملفاتي', 'ملفات جاهزة', 'المزيد']) {
      expect(find.text(tab), findsWidgets);
    }

    await tester.tap(find.text('المزيد').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600)); // "My files" may still be loading
    expect(find.text('قائمتي الأساسية'), findsOneWidget);
    expect(find.text('التحديث من الإنترنت'), findsOneWidget);
  });

  testWidgets('several channels can be selected and moved together', (tester) async {
    final db = _db(['A1', 'B2', 'C3', 'D4']);
    await _pumpEditor(tester, db);

    await tester.longPress(find.text('A1'));
    await tester.pump();
    await tester.tap(find.text('C3'));
    await tester.pump();
    expect(find.text('2 متحدّدة'), findsOneWidget);

    await tester.tap(find.text('انقل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('لآخر القائمة'));
    await tester.pumpAndSettle();

    expect(db.tvChannels.map((c) => c.name), ['B2', 'D4', 'A1', 'C3']);
    expect(find.text('2 متحدّدة'), findsNothing);
  });

  testWidgets('sort by category from the tools and undo it', (tester) async {
    final db = _db(['Random', 'beIN Sports', 'Al Jazeera', 'Spacetoon']);
    await _pumpEditor(tester, db);

    await tester.tap(find.text('الأدوات'));
    await tester.pumpAndSettle();
    expect(find.text('كل الأدوات'), findsOneWidget);
    await tester.tap(find.text('حسب النوع'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'رتّب'));
    await tester.pumpAndSettle();

    expect(db.tvChannels.map((c) => c.name), ['Al Jazeera', 'beIN Sports', 'Spacetoon', 'Random']);
    expect(find.text('فيه تعديلات لسه ما اتصدّرتش'), findsOneWidget);

    await tester.tap(find.text('رجّع'));
    await tester.pumpAndSettle();
    expect(db.tvChannels.map((c) => c.name), ['Random', 'beIN Sports', 'Al Jazeera', 'Spacetoon']);
  });

  testWidgets('sort by name, preview and duplicates from the tools', (tester) async {
    final db = _db(['Zee Aflam', 'الجزيرة', 'Al Hayah', 'الجزيرة']);
    await _pumpEditor(tester, db);

    Future<void> openTool(String title) async {
      await tester.tap(find.text('الأدوات'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    await openTool('بالاسم');
    expect(db.tvChannels.map((c) => c.name), ['الجزيرة', 'الجزيرة', 'Al Hayah', 'Zee Aflam']);

    // Same SID, no transponder: the name decides, so one «الجزيرة» goes.
    await openTool('حذف المكرّر');
    await tester.tap(find.widgetWithText(FilledButton, 'احذف 1'));
    await tester.pumpAndSettle();
    expect(db.tvChannels.map((c) => c.name), ['الجزيرة', 'Al Hayah', 'Zee Aflam']);

    await openTool('شكلها على الريسيفر');
    expect(find.text('0001'), findsOneWidget);
    expect(find.text('TV List'), findsOneWidget);
  });
}
