import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'ready_files.dart';

/// One channel file of the receiver catalog (receiver_files/catalog.json,
/// written by tool/import_receiver_files.py). One file can serve many
/// receivers.
class ReceiverFile {
  final int id;
  final String path;

  /// The name the receiver looks for (GX .sdx names), else `<id>.<ext>`.
  final String name;
  final int size;
  final String sha;

  /// nilesat, motor (many satellites) or other.
  final String sats;

  /// ar, en or empty.
  final String language;

  /// islamic, christian or none.
  final String religion;

  /// Who arranged the list (may be empty).
  final String author;
  final String date;

  /// Whether the app can edit it (null when not checked yet), and what it is.
  final bool? editable;
  final String format;
  final int tv;
  final int radio;

  const ReceiverFile({
    required this.id,
    required this.path,
    required this.name,
    required this.size,
    required this.sha,
    this.sats = 'other',
    this.language = '',
    this.religion = 'none',
    this.author = '',
    this.date = '',
    this.editable,
    this.format = '',
    this.tv = 0,
    this.radio = 0,
  });

  factory ReceiverFile.fromJson(Map<String, dynamic> j) => ReceiverFile(
        id: (j['id'] as num).toInt(),
        path: '${j['path']}',
        name: '${j['name'] ?? '${j['path']}'.split('/').last}',
        size: (j['size'] as num?)?.toInt() ?? 0,
        sha: '${j['sha256'] ?? ''}',
        sats: '${j['sats'] ?? 'other'}',
        language: '${j['language'] ?? ''}',
        religion: '${j['religion'] ?? 'none'}',
        author: '${j['author'] ?? ''}',
        date: '${j['date'] ?? ''}',
        editable: j['editable'] as bool?,
        format: '${j['format'] ?? ''}',
        tv: (j['tv'] as num?)?.toInt() ?? 0,
        radio: (j['radio'] as num?)?.toInt() ?? 0,
      );

  static const satsLabels = {'nilesat': 'نايل سات', 'motor': 'موتور (أقمار كتير)', 'other': 'أقمار تانية'};
  static const languageLabels = {'ar': 'عربي', 'en': 'إنجليزي', 'ar_en': 'عربي + إنجليزي'};
  static const religionLabels = {'islamic': 'إسلامي', 'christian': 'مسيحي'};

  /// "نايل سات • عربي • إسلامي".
  String get title => [
        satsLabels[sats] ?? sats,
        if (languageLabels[language] != null) languageLabels[language]!,
        if (religionLabels[religion] != null) religionLabels[religion]!,
      ].join(' • ');

  Uri get url => Uri.parse(ReceiverCatalog.base + path.split('/').map(Uri.encodeComponent).join('/'));

  /// The same file as a [ReadyFile] (for "new" badges, the daily check and
  /// matching a picked file).
  ReadyFile asReadyFile(String group) => ReadyFile(
        path: 'receiver_files/$path',
        title: title,
        group: group,
        size: size,
        updated: date,
        sha: sha,
        baseUrl: ReadyFilesCatalog.repo,
      );
}

/// A receiver model and the files made for it.
class ReceiverModel {
  final int id;
  final String name;
  final List<String> chips;
  final String? image;
  final List<ReceiverFileRef> files;

  const ReceiverModel({
    required this.id,
    required this.name,
    required this.chips,
    required this.files,
    this.image,
  });

  factory ReceiverModel.fromJson(Map<String, dynamic> j) => ReceiverModel(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: '${j['name'] ?? ''}',
        chips: [for (final c in (j['chips'] as List? ?? const [])) '$c'],
        image: j['image'] as String?,
        files: [
          for (final f in (j['files'] as List? ?? const []))
            ReceiverFileRef((f['id'] as num).toInt(), f['tag'] as String?),
        ],
      );

  Uri? get imageUrl => image == null ? null : Uri.parse(ReceiverCatalog.base + image!);

  /// Chips without the "+ 261" lines (software numbers), for the list.
  List<String> get mainChips => [
        for (final c in chips)
          if (!c.trimLeft().startsWith('+')) c
      ];

  /// Processor family from the chips: Sunplus, GX, HiSilicon, Montage, Ali,
  /// Amlogic, else "أخرى".
  String get family {
    final p = chips.where((c) => c.contains('معالج')).join(' ').toLowerCase();
    if (RegExp(r'hisilicon|hi3\d{3}').hasMatch(p)) return 'HiSilicon';
    if (p.contains('sunplus') || p.contains('فانيلا') || p.contains('vanill')) return 'Sunplus';
    if (p.contains('gx')) return 'GX';
    if (p.contains('montage')) return 'Montage';
    if (p.contains('ali')) return 'Ali';
    if (p.contains('amlogic')) return 'Amlogic';
    return 'أخرى';
  }
}

/// A receiver's use of a file. [tag]: "chip" (chosen by the receiver's
/// processor), "unverified" (not tried on this model) or "flash" (a full
/// flash read, for a programmer).
class ReceiverFileRef {
  final int id;
  final String? tag;
  const ReceiverFileRef(this.id, this.tag);

  String? get note => switch (tag) {
        'chip' => 'مختار حسب المعالج',
        'unverified' => 'لسه ما اتجرّبش على الموديل ده',
        'flash' => 'نسخة فلاش كاملة (للبروجرامر)',
        _ => null,
      };
}

class ReceiverCatalogData {
  final List<ReceiverModel> receivers;
  final Map<int, ReceiverFile> files;

  const ReceiverCatalogData(this.receivers, this.files);

  static const empty = ReceiverCatalogData([], {});

  List<ReceiverFile> filesOf(ReceiverModel r) => [
        for (final ref in r.files)
          if (files[ref.id] != null) files[ref.id]!
      ];

  /// The receiver's files, newest first (the catalog order otherwise).
  List<ReceiverFile> newestFirst(ReceiverModel r) {
    final list = filesOf(r);
    final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
    indexed.sort((a, b) {
      final c = b.$2.date.compareTo(a.$2.date);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }

  /// Processor families present, most receivers first ("أخرى" last).
  List<String> get families {
    final count = <String, int>{};
    for (final r in receivers) {
      count[r.family] = (count[r.family] ?? 0) + 1;
    }
    final list = count.keys.toList()
      ..sort((a, b) => a == 'أخرى'
          ? 1
          : b == 'أخرى'
              ? -1
              : count[b]!.compareTo(count[a]!));
    return list;
  }

  /// Receivers whose name or chips contain every word of [query] (Arabic
  /// letters unified, case ignored), of processor [family] when given.
  List<ReceiverModel> search(String query, {String? family}) {
    final words = _norm(query).split(' ').where((w) => w.isNotEmpty).toList();
    return [
      for (final r in receivers)
        if ((family == null || r.family == family) && words.every(_norm('${r.name} ${r.chips.join(' ')}').contains)) r
    ];
  }

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ـ', '')
      .replaceAll(RegExp(r'[\s\-_/]+'), ' ');

  /// Every file as a [ReadyFile]; the group names the receivers using it.
  List<ReadyFile> asReadyFiles() {
    final users = <int, List<String>>{};
    for (final r in receivers) {
      for (final ref in r.files) {
        users.putIfAbsent(ref.id, () => []).add(r.name);
      }
    }
    return [
      for (final f in files.values)
        f.asReadyFile(switch (users[f.id] ?? const <String>[]) {
          [] => 'ملفات الريسيفرات',
          [final one] => one,
          [final first, ...final rest] => '$first و${rest.length} ريسيفر تاني',
        }),
    ];
  }

  static ReceiverCatalogData parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final files = {
      for (final f in (j['files'] as List? ?? const []))
        (f['id'] as num).toInt(): ReceiverFile.fromJson(f as Map<String, dynamic>),
    };
    final receivers = [
      for (final r in (j['receivers'] as List? ?? const [])) ReceiverModel.fromJson(r as Map<String, dynamic>),
    ];
    return ReceiverCatalogData(receivers, files);
  }
}

/// The receiver catalog in receiver_files/ of this repository, read from
/// GitHub.
class ReceiverCatalog {
  static const String base = '${ReadyFilesCatalog.repo}receiver_files/';

  final http.Client _client;
  ReceiverCatalog({http.Client? client}) : _client = client ?? http.Client();

  Future<ReceiverCatalogData> fetch() async {
    final r = await _client.get(Uri.parse('${base}catalog.json')).timeout(const Duration(seconds: 30));
    if (r.statusCode == 404) return ReceiverCatalogData.empty;
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
    return ReceiverCatalogData.parse(utf8.decode(r.bodyBytes));
  }

  /// Downloads [f] and checks its size and SHA-256 against the catalog.
  Future<Uint8List> download(ReceiverFile f) async {
    final r = await _client.get(f.url).timeout(const Duration(seconds: 120));
    if (r.statusCode != 200) throw HttpException('الملف مش متاح دلوقتي (HTTP ${r.statusCode})');
    return verify(f, r.bodyBytes);
  }

  static Uint8List verify(ReceiverFile f, Uint8List bytes) {
    if (f.size > 0 && bytes.length != f.size) throw const FormatException('حجم الملف مش مطابق');
    if (f.sha.isNotEmpty && sha256.convert(bytes).toString() != f.sha) {
      throw const FormatException('الملف ما عداش التحقق (البصمة مختلفة)');
    }
    return bytes;
  }
}

/// What changed in the receiver catalog since this phone last looked:
/// new files, receivers that got their first file, files removed or
/// replaced. Keys are `receiver:file:sha`, so a replaced file counts as one
/// removed and one new.
class ReceiverCatalogDiff {
  /// False on the very first check: nothing is "new" yet, the catalog is
  /// only recorded.
  final bool seeded;
  final Set<String> current;
  final Set<String> newKeys;
  final int newReceivers;
  final int removed;

  const ReceiverCatalogDiff({
    required this.seeded,
    required this.current,
    required this.newKeys,
    required this.newReceivers,
    required this.removed,
  });

  int get newFiles => newKeys.length;
  bool get changed => newFiles + removed > 0;

  static Set<String> keysOf(ReceiverCatalogData data) => {
        for (final r in data.receivers)
          for (final ref in r.files)
            if (data.files[ref.id] != null) '${r.id}:${ref.id}:${data.files[ref.id]!.sha}',
      };

  static ReceiverCatalogDiff compare(ReceiverCatalogData data, Set<String>? seen) {
    final current = keysOf(data);
    if (seen == null) {
      return ReceiverCatalogDiff(seeded: false, current: current, newKeys: const {}, newReceivers: 0, removed: 0);
    }
    final seenReceivers = {for (final s in seen) s.split(':').first};
    final fresh = current.difference(seen);
    return ReceiverCatalogDiff(
      seeded: true,
      current: current,
      newKeys: fresh,
      newReceivers: {for (final s in fresh) s.split(':').first}.difference(seenReceivers).length,
      removed: seen.difference(current).length,
    );
  }

  /// "ملفات ريسيفرات جديدة: 3 / ريسيفرات جديدة: 1 / ملفات اتشالت أو اتبدلت: 2".
  String summary() => [
        if (newFiles > 0) 'ملفات ريسيفرات جديدة: $newFiles',
        if (newReceivers > 0) 'ريسيفرات جديدة: $newReceivers',
        if (removed > 0) 'ملفات اتشالت أو اتبدلت: $removed',
      ].join('\n');

  /// The new files, newest first: (receiver name, "نايل سات • عربي · date").
  List<(String, String)> newest(ReceiverCatalogData data, {int max = 5}) {
    final rows = <(String, String, String)>[];
    for (final r in data.receivers) {
      for (final ref in r.files) {
        final f = data.files[ref.id];
        if (f == null || !newKeys.contains('${r.id}:${f.id}:${f.sha}')) continue;
        rows.add((f.date, r.name, '${f.title} · ${f.date}'));
      }
    }
    rows.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final row in rows.take(max)) (row.$2, row.$3)];
  }
}

/// Remembers which receiver files this phone has seen, and when the
/// "new receiver files" notice was last shown (once a day at most).
class ReceiverCatalogSeen {
  static const _seenKey = 'receiver_catalog_seen';
  static const _dayKey = 'receiver_catalog_notice_day';

  static Future<Set<String>?> load() async {
    final p = await SharedPreferences.getInstance();
    return p.getStringList(_seenKey)?.toSet();
  }

  static Future<void> commit(ReceiverCatalogDiff d) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_seenKey, d.current.toList()..sort());
  }

  /// Whether the notice may be shown today; marks today when it may.
  static Future<bool> takeToday(DateTime now) async {
    final p = await SharedPreferences.getInstance();
    final today = '${now.year}-${now.month}-${now.day}';
    if (p.getString(_dayKey) == today) return false;
    await p.setString(_dayKey, today);
    return true;
  }
}

/// Dish's start-up notice: once the app is open, the receiver catalog is
/// compared with what this phone saw; changes are offered once a day.
class ReceiverCatalogNotice {
  ReceiverCatalogNotice._();

  /// Set when there is something to tell; the app shell shows it.
  static final ValueNotifier<(ReceiverCatalogDiff, ReceiverCatalogData)?> pending = ValueNotifier(null);

  static Future<void> check({ReceiverCatalog? catalog, DateTime? now}) async {
    try {
      final data = await (catalog ?? ReceiverCatalog()).fetch();
      if (data.receivers.isEmpty) return;
      final diff = ReceiverCatalogDiff.compare(data, await ReceiverCatalogSeen.load());
      if (!diff.seeded) {
        await ReceiverCatalogSeen.commit(diff); // first run: only record
        return;
      }
      if (!diff.changed || !await ReceiverCatalogSeen.takeToday(now ?? DateTime.now())) return;
      pending.value = (diff, data);
    } catch (_) {
      // Offline: nothing to say.
    }
  }

  /// The user looked at the catalog: everything in it is seen.
  static Future<void> markSeen(ReceiverCatalogData data) async {
    if (data.receivers.isEmpty) return;
    await ReceiverCatalogSeen.commit(ReceiverCatalogDiff.compare(data, const {}));
    pending.value = null;
  }
}
