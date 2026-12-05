// Google Play phone screenshots (1080 x 1920) of the real screens:
//   STORE_SHOTS=1 flutter test test/store_screenshots_test.dart --update-goldens
// writes them to store/play/screenshots/. Skipped in the normal test run.
import 'dart:io';

import 'package:arzoqi_sat/core/models/receiver_database.dart';
import 'package:arzoqi_sat/plugins/registry.dart';
import 'package:arzoqi_sat/ui/app_shell.dart';
import 'package:arzoqi_sat/ui/channel_editor_screen.dart';
import 'package:arzoqi_sat/ui/receiver_preview_screen.dart';
import 'package:arzoqi_sat/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _enabled = Platform.environment['STORE_SHOTS'] == '1';
const _out = '../store/play/screenshots';

Future<void> _fonts() async {
  final taj = FontLoader('Tajawal');
  for (final w in ['Regular', 'Medium', 'Bold', 'ExtraBold']) {
    taj.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Tajawal-$w.ttf').readAsBytesSync())));
  }
  await taj.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(File(
            '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')
        .readAsBytesSync())));
  await icons.load();
  // The receiver preview's 'monospace' falls back to the phone's Arabic font.
  await (FontLoader('monospace')
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Tajawal-Medium.ttf').readAsBytesSync()))))
      .load();
  const emoji = '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf';
  if (File(emoji).existsSync()) {
    await (FontLoader('Emoji')..addFont(Future.value(ByteData.sublistView(File(emoji).readAsBytesSync())))).load();
  }
}

ThemeData _theme(ThemeData t) => t.copyWith(
      textTheme: t.textTheme.apply(fontFamilyFallback: const ['Emoji']),
      primaryTextTheme: t.primaryTextTheme.apply(fontFamilyFallback: const ['Emoji']),
    );

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 1920);
  t.view.devicePixelRatio = 2.625;
  addTearDown(t.view.reset);
}

Widget _app(Widget home, {bool dark = false}) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: _theme(dark ? AppTheme.dark() : AppTheme.light()),
      home: home,
    );

Future<void> _settle(WidgetTester t) async {
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
  });
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(WidgetTester t, String name) async {
  await _settle(t);
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_out/$name.png'));
}

(ReceiverFormatPlugin, ReceiverDatabase) _open(String path) {
  final bytes = File(path).readAsBytesSync();
  final plugin = pluginForBytes(bytes)!;
  return (plugin, plugin.parse(bytes, fileName: path.split('/').last));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const arabic = 'ready_files/صن بلص داكي/داكي عربي إسلامي.bin';

  testWidgets('home', (t) async {
    await _fonts();
    _phone(t);
    await t.pumpWidget(_app(const AppShell()));
    await _shot(t, '1_home');
  }, skip: !_enabled);

  for (final dark in [false, true]) {
    testWidgets('editor ${dark ? 'dark' : 'light'}', (t) async {
      await _fonts();
      _phone(t);
      final (plugin, db) = _open(arabic);
      await t.pumpWidget(_app(ChannelEditorScreen(plugin: plugin, db: db), dark: dark));
      await _shot(t, dark ? '5_editor_dark' : '2_editor');
      if (dark) return;
      await t.tap(find.text('الأدوات'));
      await t.pumpAndSettle();
      await _shot(t, '3_tools');
    }, skip: !_enabled);
  }

  testWidgets('receiver preview', (t) async {
    await _fonts();
    _phone(t);
    final (plugin, db) = _open(arabic);
    await t.pumpWidget(_app(ReceiverPreviewScreen(db: db, maxNameChars: plugin.maxNameChars)));
    await _shot(t, '4_preview');
  }, skip: !_enabled);

  testWidgets('more', (t) async {
    await _fonts();
    _phone(t);
    await t.pumpWidget(_app(const AppShell()));
    await t.tap(find.text('المزيد').last);
    await _shot(t, '6_more');
  }, skip: !_enabled);
}
