import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/merge/channel_merger.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/core/tools/export_check.dart';
import 'package:sat_master_editor/plugins/registry.dart';

(ReceiverFormatPlugin, ReceiverDatabase) _open(String path) {
  final bytes = Uint8List.fromList(File(path).readAsBytesSync());
  final p = pluginForBytes(bytes)!;
  return (p, p.parse(bytes, fileName: path.split('/').last));
}

void _mergeAndCheck(String a, String b) {
  final (plugin, target) = _open(a);
  final (_, source) = _open(b);
  final before = target.allChannels.length;
  final r = ChannelMerger.merge(plugin as ChannelMergingFormat, target, source);
  expect(r.added + r.duplicates + r.skipped, source.allChannels.length);
  expect(target.allChannels.length, before + r.added);

  final bytes = plugin.export(target);
  final check = ExportCheck.run(plugin, target, bytes);
  expect(check.errors, isEmpty);
  expect(check.warnings, isEmpty);

  // Merging the same file again adds nothing.
  final again = plugin.parse(bytes, fileName: 'x');
  final (_, source2) = _open(b);
  final r2 = ChannelMerger.merge(plugin as ChannelMergingFormat, again, source2);
  expect(r2.added, 0);
}

void main() {
  const daki = 'ready_files/صن بلص داكي';
  test('a list merged with itself adds nothing', () {
    final (plugin, db) = _open('$daki/داكي عربي إسلامي.bin');
    final (_, same) = _open('$daki/داكي عربي إسلامي.bin');
    final r = ChannelMerger.merge(plugin as ChannelMergingFormat, db, same);
    expect(r.added, 0);
    expect(r.duplicates, greaterThan(900));
  });

  test('Sunplus: Arabic Islamic + English Christian', () {
    _mergeAndCheck('$daki/داكي عربي إسلامي.bin', '$daki/داكي إنجليزي مسيحي.bin');
  });

  test('Sunplus: Nilesat list + moving-dish list (new transponders)', () {
    final dir = Directory('ready_files/فانيلا HSP V1 و V2');
    final files = dir.listSync().whereType<File>().map((f) => f.path).toList()..sort();
    final nile = files.firstWhere((f) => f.contains('عربي إسلامي'));
    final moving = files.firstWhere((f) => f.contains('متحرك'));
    _mergeAndCheck(nile, moving);
  });

  test('Chmax: two Alpha lists', () {
    _mergeAndCheck(
        'ready_files/تشيماكس Chmax/ألفا عربي إسلامي.chl', 'ready_files/تشيماكس Chmax/ألفا إنجليزي مسيحي.chl');
  });

  test('different record layouts are refused', () {
    final (plugin, a) = _open('$daki/داكي عربي إسلامي.bin');
    final combo = Directory('ready_files/كومبو 8M').listSync().whereType<File>().first.path;
    final (_, b) = _open(combo);
    expect(() => ChannelMerger.merge(plugin as ChannelMergingFormat, a, b), throwsFormatException);
  });
}
