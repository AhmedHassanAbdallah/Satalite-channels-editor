import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app_data_service.dart';

/// A message on the home screen, set in assets/data/app_config.json of the
/// public repository without a new version of the app.
class AppBanner {
  final String text;
  final String sub;

  const AppBanner(this.text, this.sub);

  /// Each text at most this long, so the card keeps its shape.
  static const int maxLength = 120;

  /// The banner in a config, or null when its text is empty.
  static AppBanner? fromConfig(Map<String, dynamic> j) {
    final b = j['banner'];
    if (b is! Map) return null;
    String clip(Object? v) {
      final s = (v is String ? v : '').replaceAll(RegExp(r'\s+'), ' ').trim();
      return s.length > maxLength ? s.substring(0, maxLength) : s;
    }

    final text = clip(b['text']);
    return text.isEmpty ? null : AppBanner(text, clip(b['sub']));
  }
}

/// app_config.json: the copy shipped with the app, replaced by the last one
/// downloaded (the downloaded copy always wins, so editing the text on
/// GitHub is enough).
class AppConfig {
  AppConfig._();

  static const String file = 'app_config.json';

  static Future<File> _cache() async => File('${(await getApplicationSupportDirectory()).path}/online_data/$file');

  static Future<Map<String, dynamic>> _local() async {
    try {
      final f = await _cache();
      if (await f.exists()) return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {}
    try {
      return jsonDecode(await rootBundle.loadString('assets/data/$file')) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  /// The saved config: the last one downloaded, else the one shipped.
  static Future<Map<String, dynamic>> local() => _local();

  static Future<({Map<String, dynamic> json, DateTime? serverTime})?>? _online;

  /// The config online (downloaded once per run unless [again]) and the
  /// server's clock from the reply; saved as the new local copy. Null when
  /// offline.
  static Future<({Map<String, dynamic> json, DateTime? serverTime})?> online({bool again = false}) {
    if (again || _online == null) _online = _download();
    return _online!;
  }

  static Future<({Map<String, dynamic> json, DateTime? serverTime})?> _download() async {
    try {
      final r = await http.get(Uri.parse('${AppDataService.baseUrl}$file')).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final text = utf8.decode(r.bodyBytes);
      final json = jsonDecode(text) as Map<String, dynamic>;
      final f = await _cache();
      await f.parent.create(recursive: true);
      await f.writeAsString(text, flush: true);
      DateTime? time;
      try {
        final d = r.headers['date'];
        if (d != null) time = HttpDate.parse(d);
      } catch (_) {}
      return (json: json, serverTime: time);
    } catch (_) {
      _online = null;
      return null;
    }
  }

  /// The saved banner, then (when [refresh]) the one online; [onChange] is
  /// called with the online one when it differs.
  static Future<AppBanner?> banner({bool refresh = true, void Function(AppBanner?)? onChange}) async {
    final local = AppBanner.fromConfig(await _local());
    if (refresh) {
      online().then((r) {
        if (r == null) return;
        final b = AppBanner.fromConfig(r.json);
        if (b?.text != local?.text || b?.sub != local?.sub) onChange?.call(b);
      });
    }
    return local;
  }
}
