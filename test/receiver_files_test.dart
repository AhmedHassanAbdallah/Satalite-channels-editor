import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/library/receiver_catalog.dart';
import 'package:sat_master_editor/core/tools/export_check.dart';
import 'package:sat_master_editor/core/tools/list_tools.dart';
import 'package:sat_master_editor/plugins/registry.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_flash_dump.dart';

/// Every file of receiver_files/ is checked with the app's own parsers: the
/// catalog must say truly whether the app can edit it, and an editable file
/// must export, unchanged, the very same bytes and survive an edit.
///
/// After importing a new collection (tool/import_receiver_files.py), run
/// `UPDATE_RECEIVER_CATALOG=1 flutter test test/receiver_files_test.dart`
/// to write these fields into catalog.json.
void main() {
  final catalogFile = File('receiver_files/catalog.json');
  if (!catalogFile.existsSync()) return;
  final json = jsonDecode(catalogFile.readAsStringSync()) as Map<String, dynamic>;
  final update = Platform.environment['UPDATE_RECEIVER_CATALOG'] == '1';
  final entries = (json['files'] as List).cast<Map<String, dynamic>>();

  test('catalog is consistent', () {
    final data = ReceiverCatalogData.parse(catalogFile.readAsStringSync());
    expect(data.receivers, isNotEmpty);
    for (final r in data.receivers) {
      expect(r.name.trim(), isNotEmpty);
      expect(r.files, isNotEmpty, reason: r.name);
      for (final f in r.files) {
        expect(data.files.containsKey(f.id), isTrue, reason: '${r.name}: file ${f.id}');
      }
      if (r.image != null) expect(File('receiver_files/${r.image}').existsSync(), isTrue, reason: r.image);
    }
    final used = {for (final r in data.receivers) ...r.files.map((f) => f.id)};
    expect(data.files.keys.toSet().difference(used), isEmpty, reason: 'files no receiver uses');
    expect(data.search('sunplus 1506'), isNotEmpty);
  });

  for (final e in entries) {
    test('${e['path']}', () {
      final bytes = File('receiver_files/${e['path']}').readAsBytesSync();
      expect(bytes.length, e['size']);
      final found = _check(bytes);
      if (update) {
        e
          ..['format'] = found.format
          ..['editable'] = found.editable
          ..['tv'] = found.tv
          ..['radio'] = found.radio;
      } else {
        expect(e['editable'], found.editable, reason: 'run with UPDATE_RECEIVER_CATALOG=1 after an import');
        expect(e['format'], found.format);
        expect(e['tv'], found.tv);
        expect(e['radio'], found.radio);
      }
    });
  }

  if (update) {
    tearDownAll(() {
      catalogFile.writeAsStringSync('${const JsonEncoder.withIndent(' ').convert(json)}\n');
    });
  }
}

typedef _Found = ({bool editable, String format, int tv, int radio});

_Found _check(Uint8List bytes) {
  var data = bytes;
  var plugin = pluginForBytes(bytes);
  var via = '';
  if (plugin == null && SunplusFlashDump.looks(bytes)) {
    try {
      data = SunplusFlashDump.toDb15(bytes);
      plugin = pluginForBytes(data);
      via = 'فلاش ← ';
    } on FormatException {
      plugin = null;
    }
  }
  if (plugin == null) {
    expect(inspectFile(bytes).supported, isFalse);
    return (editable: false, format: inspectFile(bytes).title, tv: 0, radio: 0);
  }
  final db = plugin.parse(data, fileName: 'check');
  final tv = db.tvChannels.length, radio = db.radioChannels.length;
  expect(tv + radio, greaterThan(0));
  expect(_same(plugin.export(db), data), isTrue, reason: 'unchanged export must be byte-identical');
  db.removeChannels(ListTools.duplicates(db, db.allChannels).toSet());
  ListTools.sortByName(db.tvChannels);
  ListTools.sortByName(db.radioChannels);
  db.allChannels.first.name = 'Test 1';
  final check = ExportCheck.run(plugin, db, plugin.export(db));
  expect(check.errors, isEmpty);
  expect(check.warnings, isEmpty);
  return (editable: true, format: '$via${plugin.displayName}', tv: tv, radio: radio);
}

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
