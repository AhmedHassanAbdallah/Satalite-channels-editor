import 'dart:convert';

import 'package:http/http.dart' as http;

/// Newer app builds on the repository's Releases page. Every build of the
/// main branch is published as tag `build-<number>` with the APK attached.
class AppUpdate {
  AppUpdate._();

  /// Set by the release build (`--dart-define=BUILD_NUMBER=...`); 0 in a
  /// build made by hand.
  static const int currentBuild = int.fromEnvironment('BUILD_NUMBER');

  static const String _latest =
      'https://api.github.com/repos/AhmedHassanAbdallah/Satalite-channels-editor/releases/latest';

  /// Always the newest APK.
  static const String apkUrl =
      'https://github.com/AhmedHassanAbdallah/Satalite-channels-editor/releases/latest/download/arzoqi-sat.apk';

  static const String releasesUrl = 'https://github.com/AhmedHassanAbdallah/Satalite-channels-editor/releases';

  /// The Google Play build (`--dart-define=STORE=play`): Play updates the
  /// app itself (its policy forbids updating from elsewhere), so the update
  /// tile opens the store page instead of the GitHub APK.
  static const bool fromPlayStore = String.fromEnvironment('STORE') == 'play';

  static const String playStoreUrl = 'https://play.google.com/store/apps/details?id=com.arzoqi.sat';

  /// The newest published build, or throws when the server cannot be reached.
  static Future<ReleaseInfo> latest({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final r = await c.get(Uri.parse(_latest),
          headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      return ReleaseInfo.fromJson(jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>);
    } finally {
      if (client == null) c.close();
    }
  }
}

class ReleaseInfo {
  final int build;
  final String title;
  final String notes;
  final DateTime? published;

  const ReleaseInfo({required this.build, required this.title, required this.notes, this.published});

  factory ReleaseInfo.fromJson(Map<String, dynamic> j) {
    final tag = (j['tag_name'] ?? '').toString();
    return ReleaseInfo(
      build: int.tryParse(RegExp(r'(\d+)$').firstMatch(tag)?.group(1) ?? '') ?? 0,
      title: (j['name'] ?? tag).toString(),
      notes: (j['body'] ?? '').toString(),
      published: DateTime.tryParse((j['published_at'] ?? '').toString()),
    );
  }

  /// Whether this release is newer than the running app (unknown → true).
  bool get isNewer => AppUpdate.currentBuild == 0 || build > AppUpdate.currentBuild;
}
