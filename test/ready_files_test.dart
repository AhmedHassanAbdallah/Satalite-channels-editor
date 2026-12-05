import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/tools/export_check.dart';
import 'package:sat_master_editor/core/tools/list_tools.dart';
import 'package:sat_master_editor/plugins/registry.dart';

/// Every channel list in ready_files/ (real receiver files) must open and,
/// unchanged, export the very same bytes. Pictures, the flash backup and the
/// Starnet .SERVICE files are published for download only.
void main() {
  final root = Directory('ready_files');
  final files = root.existsSync()
      ? (root
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => !RegExp(r'(index\.json|README\.md|\.(jpe?g|png|webp))$', caseSensitive: false).hasMatch(f.path))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
      : <File>[];
  final downloadOnly = RegExp(r'(dump_all\.bin|\.SERVICE)$');

  for (final f in files) {
    final name = f.path.substring(root.path.length + 1);
    test(name, () {
      final bytes = f.readAsBytesSync();
      final plugin = pluginForBytes(bytes);
      if (downloadOnly.hasMatch(name)) {
        expect(plugin, isNull, reason: 'download-only file');
        expect(inspectFile(bytes).supported, isFalse);
        return;
      }
      expect(plugin, isNotNull, reason: 'no format recognised');
      final db = plugin!.parse(bytes, fileName: name.split('/').last);
      expect(db.tvChannels.length + db.radioChannels.length, greaterThan(0));
      expect(_same(plugin.export(db), bytes), isTrue, reason: 'unchanged export must be byte-identical');

      // Edited (duplicates removed, sorted by name, one rename, favourites
      // cleared), the file must read back with the same channels in order.
      db.removeChannels(ListTools.duplicates(db, db.allChannels).toSet());
      ListTools.sortByName(db.tvChannels);
      ListTools.sortByName(db.radioChannels);
      ListTools.clearFavorites(db.allChannels);
      final first = db.allChannels.first;
      first.name = 'Test 1';
      final last = db.allChannels.last;
      if (last.hidden != null) last.hidden = !last.hidden!;
      final check = ExportCheck.run(plugin, db, plugin.export(db));
      expect(check.errors, isEmpty);
      expect(check.warnings, isEmpty);
    });
  }
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
