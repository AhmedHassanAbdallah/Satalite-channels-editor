import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../arabize/arabizer.dart';
import '../cleaner/channel_cleaner.dart';
import '../logos/channel_logos.dart';
import '../settings/app_settings.dart';
import '../sync/cloud_frequency_sync.dart';

class DataUpdateResult {
  final int updatedFiles;
  final List<String> failedFiles;

  /// Files the server answered 404 for (not published on the main branch yet).
  final List<String> notPublished;
  final DateTime time;

  const DataUpdateResult({
    required this.updatedFiles,
    required this.failedFiles,
    this.notPublished = const [],
    required this.time,
  });

  bool get ok => failedFiles.isEmpty;
}

/// Online data used by the app: Arabic names dictionary, test/adult filters and
/// the daily Nilesat feed. They live in assets/data/ of this repository; the app
/// ships a copy and downloads newer ones from GitHub.
class AppDataService {
  static const String baseUrl =
      'https://raw.githubusercontent.com/AhmedHassanAbdallah/Satalite-channels-editor/HEAD/assets/data/';

  static const String namesFile = 'channel_names_ar.json';
  static const String filtersFile = 'channel_filters.json';
  static const String nilesatFile = 'nilesat_latest.json';
  static const String logosFile = 'channel_logos.json';
  static const List<String> files = [namesFile, filtersFile, nilesatFile, logosFile];

  static Future<File> _cacheFile(String name) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/online_data/$name');
  }

  /// Newest of the downloaded copy and the copy shipped with the app.
  static Future<Map<String, dynamic>> loadJson(String name) async {
    final bundled = jsonDecode(await rootBundle.loadString('assets/data/$name')) as Map<String, dynamic>;
    try {
      final f = await _cacheFile(name);
      if (await f.exists()) {
        final cached = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        if (_stamp(cached).compareTo(_stamp(bundled)) >= 0) return cached;
      }
    } catch (_) {
      // Unreadable cache: fall back to the shipped copy.
    }
    return bundled;
  }

  static String _stamp(Map<String, dynamic> j) {
    final v = (j['version'] as num?)?.toInt() ?? 0;
    final t = (j['updated_at'] ?? j['updated'] ?? '').toString();
    return '${v.toString().padLeft(6, '0')}|$t';
  }

  static Future<ChannelNameDictionary> loadDictionary() async =>
      ChannelNameDictionary.fromJson(await loadJson(namesFile));

  static Future<ChannelCleaner> loadCleaner() async => ChannelCleaner.fromJson(await loadJson(filtersFile));

  static Future<ChannelLogos> loadLogos({ChannelNameDictionary? dictionary}) async =>
      ChannelLogos.fromJson(await loadJson(logosFile), dictionary: dictionary);

  static Future<NilesatFeed> loadNilesatFeed() async => NilesatFeed.fromJson(await loadJson(nilesatFile));

  /// Downloads every data file; a file is only saved when it parses as JSON.
  static Future<DataUpdateResult> updateFromInternet() async {
    var updated = 0;
    final failed = <String>[];
    final notPublished = <String>[];
    for (final name in files) {
      try {
        final resp = await http.get(Uri.parse('$baseUrl$name')).timeout(const Duration(seconds: 20));
        if (resp.statusCode == 404) {
          notPublished.add(name);
          failed.add(name);
          continue;
        }
        if (resp.statusCode != 200) throw HttpException('HTTP ${resp.statusCode}');
        final text = utf8.decode(resp.bodyBytes);
        jsonDecode(text) as Map<String, dynamic>;
        final f = await _cacheFile(name);
        await f.parent.create(recursive: true);
        await f.writeAsString(text, flush: true);
        updated++;
      } catch (_) {
        failed.add(name);
      }
    }
    final now = DateTime.now();
    if (updated > 0) await AppSettings.setLastDataUpdate(now);
    return DataUpdateResult(
      updatedFiles: updated,
      failedFiles: failed,
      notPublished: notPublished,
      time: now,
    );
  }
}
