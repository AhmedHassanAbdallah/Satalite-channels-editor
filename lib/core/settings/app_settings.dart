import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small user preferences kept on the device.
class AppSettings {
  static const int minNameLength = 8;
  static const int maxNameLength = 40;
  static const int defaultNameLength = 20;

  static const _kNameLength = 'max_name_length';
  static const _kLastDataUpdate = 'last_data_update';
  static const _kTheme = 'theme_mode';

  /// Light, dark or the phone's setting; the app rebuilds when it changes.
  static final ValueNotifier<ThemeMode> themeMode = ValueNotifier(ThemeMode.system);

  static Future<void> loadThemeMode() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(_kTheme);
      themeMode.value = ThemeMode.values.firstWhere((m) => m.name == v, orElse: () => ThemeMode.system);
    } catch (_) {}
  }

  static Future<void> setThemeMode(ThemeMode mode) async {
    themeMode.value = mode;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_kTheme, mode.name);
    } catch (_) {}
  }

  static Future<int> getMaxNameLength() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getInt(_kNameLength) ?? defaultNameLength;
    return v.clamp(minNameLength, maxNameLength);
  }

  static Future<void> setMaxNameLength(int value) async {
    final p = await SharedPreferences.getInstance();
    await p.setInt(_kNameLength, value.clamp(minNameLength, maxNameLength));
  }

  static Future<DateTime?> getLastDataUpdate() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString(_kLastDataUpdate);
    return s == null ? null : DateTime.tryParse(s);
  }

  static Future<void> setLastDataUpdate(DateTime time) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLastDataUpdate, time.toIso8601String());
  }
}
