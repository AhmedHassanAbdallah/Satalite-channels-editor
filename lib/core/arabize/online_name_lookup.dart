import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../codecs/arabic_codecs.dart';
import 'arabizer.dart';

/// Official Arabic names of channels from Wikidata (the open database behind
/// Wikipedia): a channel is accepted only when Wikidata describes it as a
/// TV/radio channel and its English name or alias is the name in the file.
/// Results (found or not) are cached on the phone.
class OnlineNameLookup {
  static const String _api = 'https://www.wikidata.org/w/api.php';
  static const Map<String, String> _headers = {
    'User-Agent': 'SatMasterEditor/0.4 (satellite channel list editor)',
  };

  /// What Wikidata calls a channel in the item description.
  static final RegExp _channelWords = RegExp(
    r'\b(television|tv|channel|broadcaster|broadcasting|radio|station|network|satellite)\b',
    caseSensitive: false,
  );

  final http.Client _client;
  final Duration timeout;
  final int parallel;
  Map<String, String>? _cache;

  OnlineNameLookup({http.Client? client, this.timeout = const Duration(seconds: 12), this.parallel = 4})
      : _client = client ?? http.Client();

  static Future<File> _cacheFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/online_data/online_names_cache.json');
  }

  Future<Map<String, String>> _loadCache() async {
    if (_cache != null) return _cache!;
    try {
      final f = await _cacheFile();
      if (await f.exists()) {
        _cache = (jsonDecode(await f.readAsString()) as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));
        return _cache!;
      }
    } catch (_) {
      // No cache (tests, first run or unreadable file).
    }
    return _cache = {};
  }

  Future<void> _saveCache() async {
    try {
      final f = await _cacheFile();
      await f.parent.create(recursive: true);
      await f.writeAsString(jsonEncode(_cache));
    } catch (_) {
      // Caching is optional.
    }
  }

  /// Arabic names by [ChannelNameDictionary.latinKey] for [names] (Latin
  /// channel names without quality tags). Names not found are left out.
  /// [onProgress] gets (done, total). Never throws; returns what it found.
  Future<Map<String, String>> lookup(
    Iterable<String> names, {
    void Function(int done, int total)? onProgress,
  }) async {
    final cache = await _loadCache();
    final byKey = <String, String>{};
    for (final n in names) {
      final k = ChannelNameDictionary.latinKey(n);
      if (k.length >= 2) byKey.putIfAbsent(k, () => n.trim());
    }
    final todo = byKey.keys.where((k) => !cache.containsKey(k)).toList();
    var done = 0;
    onProgress?.call(0, todo.length);

    var failures = 0;
    final queue = [...todo];
    Future<void> worker() async {
      while (queue.isNotEmpty && failures < 5) {
        final key = queue.removeLast();
        try {
          final ar = await _find(byKey[key]!, key);
          cache[key] = ar ?? '';
        } catch (_) {
          failures++; // offline or blocked: stop soon, keep what we have
        }
        onProgress?.call(++done, todo.length);
      }
    }

    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
    if (todo.isNotEmpty) await _saveCache();
    return {
      for (final k in byKey.keys)
        if ((cache[k] ?? '').isNotEmpty) k: cache[k]!,
    };
  }

  Future<Map<String, dynamic>> _get(Map<String, String> query) async {
    final uri = Uri.parse(_api).replace(queryParameters: {...query, 'format': 'json'});
    final resp = await _client.get(uri, headers: _headers).timeout(timeout);
    if (resp.statusCode != 200) throw HttpException('HTTP ${resp.statusCode}');
    return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
  }

  /// Arabic label of the channel called [name], or null.
  Future<String?> _find(String name, String key) async {
    final search = await _get({
      'action': 'wbsearchentities',
      'search': name,
      'language': 'en',
      'uselang': 'en',
      'type': 'item',
      'limit': '7',
    });
    final ids = <String>[];
    for (final r in (search['search'] as List? ?? const [])) {
      final m = r as Map<String, dynamic>;
      final desc = '${m['description'] ?? ''}';
      final label = '${m['label'] ?? ''}';
      final match = (m['match'] as Map?)?['text']?.toString() ?? label;
      final sameName = ChannelNameDictionary.latinKey(label) == key || ChannelNameDictionary.latinKey(match) == key;
      if (sameName && _channelWords.hasMatch(desc)) ids.add('${m['id']}');
    }
    if (ids.isEmpty) return null;

    final entities = await _get({
      'action': 'wbgetentities',
      'ids': ids.join('|'),
      'props': 'labels',
      'languages': 'ar',
    });
    final map = entities['entities'] as Map<String, dynamic>? ?? const {};
    for (final id in ids) {
      final labels = (map[id] as Map<String, dynamic>?)?['labels'] as Map<String, dynamic>?;
      final ar = (labels?['ar'] as Map<String, dynamic>?)?['value']?.toString();
      final clean = ar == null ? null : cleanArabicName(ar);
      if (clean != null) return clean;
    }
    return null;
  }

  /// Usable receiver name from a Wikidata label: no "(...)" notes, Western
  /// digits, only characters both receiver codecs can store; null otherwise.
  static String? cleanArabicName(String label) {
    var s = label.replaceAll(RegExp(r'\s*[(\[].*?[)\]]\s*'), ' ');
    s = s.replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0660}');
    s = s.replaceAll(RegExp('[ً-ْـ]'), ''); // tashkeel, tatweel
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isEmpty || !containsArabic(s)) return null;
    for (final c in s.runes) {
      final ascii = c >= 0x20 && c < 0x7F;
      final arabic = c >= 0x0621 && c <= 0x064A;
      if (!ascii && !arabic && c != 0x060C) return null;
    }
    if (Windows1256Codec.decode(Windows1256Codec.encode(s)) != s) return null;
    if (Iso88596Codec.decode(Iso88596Codec.encode(s)) != s) return null;
    return s;
  }
}
