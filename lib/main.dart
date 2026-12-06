import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/library/daily_check.dart';
import 'core/library/receiver_catalog.dart';
import 'core/settings/app_settings.dart';
import 'ui/app_shell.dart';
import 'ui/integrity_gate.dart';
import 'ui/license_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  DailyCheck.start();
  ReceiverCatalogNotice.check();
  AppSettings.loadThemeMode();
  runApp(const ArzoqiSatApp());
}

class ArzoqiSatApp extends StatelessWidget {
  const ArzoqiSatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
        valueListenable: AppSettings.themeMode,
        builder: (context, mode, _) => MaterialApp(
              title: 'أرزقي سات',
              debugShowCheckedModeBanner: false,
              locale: const Locale('ar'),
              supportedLocales: const [Locale('ar'), Locale('en')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: mode,
              home: const IntegrityGate(child: LicenseGate(child: AppShell())),
            ));
  }
}
