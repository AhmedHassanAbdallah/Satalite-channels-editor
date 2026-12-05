import 'dart:io';
import 'dart:ui' show Color, DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'ready_files.dart';

/// Runs in a background isolate started by Android's WorkManager.
@pragma('vm:entry-point')
void dailyCheckDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      await DailyCheck.run();
    } catch (_) {
      // Offline or the catalog is not published yet: try again tomorrow.
    }
    return true;
  });
}

/// Once a day (Android), looks at the ready files catalog and shows a
/// notification when files were added or updated. Only the small index is
/// downloaded; files download when the user opens them.
class DailyCheck {
  static const String uniqueName = 'ready-files-daily';
  static const String taskName = 'ready-files-check';
  static const String payload = 'ready_files';
  static const String _kEnabled = 'daily_check_enabled';
  static const String _kNotified = 'ready_files_notified';
  static const String _kAsked = 'notifications_asked';
  static const String _channelId = 'ready_files';
  static const int _notificationId = 7001;

  /// Tab the app should switch to after a notification tap (2 = ready files).
  static final ValueNotifier<int?> openTab = ValueNotifier(null);

  static final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// Files to announce and the keys to remember. The first run (nothing
  /// seen or announced yet) only records the current catalog.
  static (List<ReadyFile>, List<String>) decide(
    List<ReadyFile> files,
    List<String>? seen,
    List<String>? notified,
  ) {
    final keys = [for (final f in files) f.key];
    if (seen == null && notified == null) return (const [], keys);
    final known = {...?seen, ...?notified};
    return (
      [
        for (final f in files)
          if (!f.isImage && !known.contains(f.key)) f
      ],
      keys
    );
  }

  /// Notification text for [fresh] (not empty).
  static (String, String) message(List<ReadyFile> fresh) {
    // A receiver catalog file is named with its receivers.
    String name(ReadyFile f) => f.path.startsWith('receiver_files/') ? '${f.title} (${f.group})' : f.title;
    if (fresh.length == 1) return ('ملف جاهز جديد', 'اتضاف «${name(fresh.single)}». افتح التطبيق وحمّله.');
    final names = fresh.take(3).map(name).join('، ');
    return ('${fresh.length} ملفات جاهزة جديدة', '$names${fresh.length > 3 ? '…' : ''}');
  }

  static Future<void> _initNotifications({bool foreground = false}) async {
    await _notifications.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_notify')),
      onDidReceiveNotificationResponse: foreground
          ? (r) {
              if (r.payload == payload) openTab.value = 2;
            }
          : null,
    );
  }

  /// Background work: fetch the index, compare, notify.
  static Future<void> run() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    if (!(prefs.getBool(_kEnabled) ?? true)) return;
    final files = await ReadyFilesCatalog.fetchAll();
    final (fresh, keys) =
        decide(files, prefs.getStringList(ReadyFilesCatalog.seenKey), prefs.getStringList(_kNotified));
    await prefs.setStringList(_kNotified, keys);
    if (fresh.isEmpty) return;
    await _initNotifications();
    final (title, body) = message(fresh);
    await _notifications.show(
      id: _notificationId,
      title: title,
      body: body,
      payload: payload,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          'ملفات جاهزة جديدة',
          channelDescription: 'تنبيه مرة في اليوم لما يتضاف ملف قنوات جاهز',
          color: Color(0xFF7C3AED),
        ),
      ),
    );
  }

  /// Called once at app start: notification taps and the daily schedule.
  static Future<void> start() async {
    if (!supported) return;
    try {
      await _initNotifications(foreground: true);
      final launch = await _notifications.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp == true && launch?.notificationResponse?.payload == payload) {
        openTab.value = 2;
      }
      await Workmanager().initialize(dailyCheckDispatcher);
      if (await isEnabled()) await _schedule();
    } catch (_) {
      // The app works without background checks.
    }
  }

  static Future<void> _schedule() => Workmanager().registerPeriodicTask(
        uniqueName,
        taskName,
        frequency: const Duration(hours: 24),
        initialDelay: const Duration(hours: 1),
        constraints: Constraints(networkType: NetworkType.connected, requiresBatteryNotLow: true),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
      );

  static Future<bool> isEnabled() async => (await SharedPreferences.getInstance()).getBool(_kEnabled) ?? true;

  /// Turns the daily check on or off; turning it on asks for the
  /// notification permission. Returns whether notifications are allowed.
  static Future<bool> setEnabled(bool on) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, on);
    if (!supported) return true;
    try {
      if (!on) {
        await Workmanager().cancelByUniqueName(uniqueName);
        return true;
      }
      await _schedule();
      return await _requestPermission();
    } catch (_) {
      return false;
    }
  }

  /// Asks for the notification permission the first time only.
  static Future<void> askPermissionOnce() async {
    if (!supported) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_kAsked) == true || !(prefs.getBool(_kEnabled) ?? true)) return;
    await prefs.setBool(_kAsked, true);
    try {
      await _requestPermission();
    } catch (_) {}
  }

  static Future<bool> _requestPermission() async =>
      await _notifications
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission() ??
      true;
}
