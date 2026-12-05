import 'dart:io';

import 'package:flutter/services.dart';

/// Whether the running app is the original أرزقي سات: on Android, the
/// package name and the certificate the APK is signed with (read by
/// MainActivity over the `arzoqi/integrity` channel). A copy someone
/// unpacked, changed and signed again with their own key does not pass.
///
/// Only release builds signed with the upload key check
/// (`--dart-define=CERT_CHECK=1`, set by CI when the key is there). The
/// Google Play build is signed by Google's app signing key, whose SHA-256
/// comes from `--dart-define=PLAY_CERT_SHA256` (Play Console → App
/// integrity); without it only the package name is checked there.
class AppIntegrity {
  AppIntegrity._();

  static const bool enforced = bool.fromEnvironment('CERT_CHECK');
  static const String packageName = 'com.arzoqi.sat';

  /// SHA-256 of the upload key's certificate (alias `arzoqi`).
  static const String uploadCert = 'D085AC043D850BD320F641B29D7BC7370CCE7831777FC91AFA7A2E73D7FC0FEA';

  static const String _playCert = String.fromEnvironment('PLAY_CERT_SHA256');

  static const MethodChannel _channel = MethodChannel('arzoqi/integrity');

  /// "AB:CD:..." or "abcd..." → "ABCD...".
  static String normalize(String sha) => sha.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();

  /// Certificates this build accepts (empty: the certificate is not checked).
  static Set<String> acceptedCerts({String playCert = _playCert, bool playBuild = _playBuild}) {
    final play = normalize(playCert);
    if (playBuild) return play.length == 64 ? {play} : const {};
    return {uploadCert, if (play.length == 64) play};
  }

  static const bool _playBuild = String.fromEnvironment('STORE') == 'play';

  /// Whether an app with [package] signed with [certs] is the original.
  static bool isGenuine(String package, List<String> certs, {Set<String>? accepted}) {
    if (package != packageName) return false;
    final ok = accepted ?? acceptedCerts();
    if (ok.isEmpty) return true;
    return certs.map(normalize).any(ok.contains);
  }

  /// False when the check failed, or when the channel is gone (the app's
  /// own MainActivity always answers it). A phone whose package manager
  /// throws counts as genuine, so a real user is never locked out by it.
  static Future<bool> check() async {
    if (!enforced || !Platform.isAndroid) return true;
    try {
      final r = await _channel.invokeMapMethod<String, Object?>('signature');
      if (r == null) return false;
      final certs = [for (final c in (r['certs'] as List? ?? const [])) c.toString()];
      return isGenuine(r['package']?.toString() ?? '', certs);
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return true;
    }
  }
}
