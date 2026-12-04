import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// One saved file in "My files".
class LibraryEntry {
  final String id;
  String name;
  final String formatLabel;
  final int tv;
  final int radio;
  final int size;
  final DateTime savedAt;

  /// 'opened' (copy of a file the user opened), 'edited' (exported by the
  /// app) or 'ready' (downloaded from the ready files).
  final String kind;

  LibraryEntry({
    required this.id,
    required this.name,
    required this.formatLabel,
    required this.tv,
    required this.radio,
    required this.size,
    required this.savedAt,
    required this.kind,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'format': formatLabel,
        'tv': tv,
        'radio': radio,
        'size': size,
        'saved': savedAt.toIso8601String(),
        'kind': kind,
      };

  factory LibraryEntry.fromJson(Map<String, dynamic> j) => LibraryEntry(
        id: '${j['id']}',
        name: '${j['name']}',
        formatLabel: '${j['format'] ?? ''}',
        tv: (j['tv'] as num?)?.toInt() ?? 0,
        radio: (j['radio'] as num?)?.toInt() ?? 0,
        size: (j['size'] as num?)?.toInt() ?? 0,
        savedAt: DateTime.tryParse('${j['saved']}') ?? DateTime.fromMillisecondsSinceEpoch(0),
        kind: '${j['kind'] ?? 'opened'}',
      );
}

/// Files kept inside the app (a private folder), newest first. The same
/// bytes are stored once.
class FileLibrary {
  final Directory? _root;
  FileLibrary({Directory? root}) : _root = root;

  static final FileLibrary instance = FileLibrary();

  Future<Directory> _dir() async {
    final base = _root ?? Directory('${(await getApplicationSupportDirectory()).path}/library');
    await base.create(recursive: true);
    return base;
  }

  Future<File> _index() async => File('${(await _dir()).path}/index.json');

  Future<List<LibraryEntry>> list() async {
    try {
      final f = await _index();
      if (!await f.exists()) return [];
      final raw = jsonDecode(await f.readAsString()) as List;
      final all = [for (final e in raw) LibraryEntry.fromJson(e as Map<String, dynamic>)];
      all.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return all;
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(List<LibraryEntry> all) async {
    final f = await _index();
    await f.writeAsString(jsonEncode([for (final e in all) e.toJson()]), flush: true);
  }

  /// FNV-1a of the bytes: same content = same id.
  static String fingerprint(Uint8List b) {
    var h = 0x811C9DC5;
    for (final x in b) {
      h = ((h ^ x) * 0x01000193) & 0xFFFFFFFF;
    }
    return '${h.toRadixString(16).padLeft(8, '0')}${b.length.toRadixString(16)}';
  }

  Future<LibraryEntry> save(
    String name,
    Uint8List bytes, {
    String formatLabel = '',
    int tv = 0,
    int radio = 0,
    String kind = 'opened',
  }) async {
    final id = fingerprint(bytes);
    final all = await list();
    all.removeWhere((e) => e.id == id);
    final dir = await _dir();
    await File('${dir.path}/$id.bin').writeAsBytes(bytes, flush: true);
    final entry = LibraryEntry(
      id: id,
      name: name,
      formatLabel: formatLabel,
      tv: tv,
      radio: radio,
      size: bytes.length,
      savedAt: DateTime.now(),
      kind: kind,
    );
    all.insert(0, entry);
    await _write(all);
    return entry;
  }

  Future<Uint8List> read(LibraryEntry e) async => File('${(await _dir()).path}/${e.id}.bin').readAsBytes();

  Future<void> rename(LibraryEntry e, String name) async {
    final all = await list();
    for (final x in all) {
      if (x.id == e.id) x.name = name;
    }
    e.name = name;
    await _write(all);
  }

  Future<void> delete(LibraryEntry e) async {
    final all = await list()
      ..removeWhere((x) => x.id == e.id);
    final f = File('${(await _dir()).path}/${e.id}.bin');
    if (await f.exists()) await f.delete();
    await _write(all);
  }
}
