import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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
  static const languageLabels = {'ar': 'عربي', 'en': 'إنجليزي'};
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

  /// Receivers whose name or chips contain every word of [query] (Arabic
  /// letters unified, case ignored).
  List<ReceiverModel> search(String query) {
    final words = _norm(query).split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return receivers;
    return [
      for (final r in receivers)
        if (words.every(_norm('${r.name} ${r.chips.join(' ')}').contains)) r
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

  Future<Uint8List> download(ReceiverFile f) async {
    final r = await _client.get(f.url).timeout(const Duration(seconds: 120));
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
    return r.bodyBytes;
  }
}
