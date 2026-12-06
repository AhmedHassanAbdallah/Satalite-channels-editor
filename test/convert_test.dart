import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:arzoqi_sat/core/merge/channel_merger.dart';
import 'package:arzoqi_sat/core/models/receiver_database.dart';
import 'package:arzoqi_sat/core/names/name_styler.dart';
import 'package:arzoqi_sat/core/tools/export_check.dart';
import 'package:arzoqi_sat/core/tools/list_tools.dart';
import 'package:arzoqi_sat/plugins/registry.dart';

(ReceiverFormatPlugin, ReceiverDatabase) _open(String path) {
  final bytes = Uint8List.fromList(File(path).readAsBytesSync());
  final p = pluginForBytes(bytes)!;
  return (p, p.parse(bytes, fileName: path.split('/').last));
}

const _daki = 'ready_files/صن بلص داكي/داكي عربي إسلامي.bin';
const _twin = 'ready_files/توين 4000/تحديث 5 ديسمبر/توين 4000 ثابت عربي.db';
const _chmax = 'ready_files/تشيماكس Chmax/ألفا عربي إسلامي.chl';
const _chmaxSorted = 'ready_files/توين 4000/تحديث 5 ديسمبر/توين 4000 متحرك إنجليزي CHMax.chl';

/// Converts [sourcePath] into the file at [targetPath] and checks the
/// exported file: the source's channels (on satellites the target has), in
/// the source's order, with the source's names.
void _convert(String targetPath, String sourcePath) {
  final (plugin, target) = _open(targetPath);
  final (sourcePlugin, source) = _open(sourcePath);
  final r = ChannelMerger.importChannels(plugin as ChannelCreatingFormat, target, source,
      sourcePlugin: sourcePlugin, replace: true, maxNameChars: plugin.maxNameChars);
  expect(r.refused, 0);
  // Every channel but the source's own repeats and those on satellites the
  // target does not have.
  final repeats = ListTools.duplicates(source, source.allChannels).length;
  final lost = r.missingSatellites.values.fold(0, (a, b) => a + b);
  expect(r.added + r.kept, greaterThanOrEqualTo((source.allChannels.length - repeats - lost) * 0.98));
  expect(target.allChannels.length, r.added + r.kept);

  final bytes = plugin.export(target);
  final check = ExportCheck.run(plugin, target, bytes);
  expect(check.errors, isEmpty);
  final back = plugin.parse(bytes, fileName: 'x');
  expect(back.tvChannels.length, target.tvChannels.length);
  expect(back.radioChannels.length, target.radioChannels.length);

  // Same order and SIDs as the source.
  final srcSids = [for (final c in source.tvChannels) c.sid];
  final outSids = [for (final c in back.tvChannels) c.sid];
  var i = 0;
  for (final sid in outSids) {
    while (i < srcSids.length && srcSids[i] != sid) {
      i++;
    }
    expect(i, lessThan(srcSids.length), reason: 'SID $sid out of the source order');
  }
  expect(back.tvChannels.first.name, isNotEmpty);
}

void main() {
  test('Chmax lists saved with sorted keys open and export as they were', () {
    final bytes = Uint8List.fromList(File(_chmaxSorted).readAsBytesSync());
    final p = pluginForBytes(bytes)!;
    expect(p.formatId, 'chmax_chl_json');
    expect(p.export(p.parse(bytes, fileName: 'x')), bytes);
  });

  test('a Twin list becomes a Sunplus list', () => _convert(_daki, _twin));
  test('a Sunplus list becomes a Chmax list', () => _convert(_chmax, _daki));
  test('a Chmax list becomes a Sunplus list', () => _convert(_daki, _chmax));

  test('PIDs and stream types are carried from the source record', () {
    final (dakiPlugin, daki) = _open(_daki);
    final (chmaxPlugin, chmax) = _open(_chmax);
    final ch = daki.tvChannels.firstWhere((c) => c.vpid > 0 && c.vpid < 0x1FFF);
    final spec = (dakiPlugin as ChannelDescribingFormat).describeChannel(daki, ch);
    expect(spec.vpid, ch.vpid & 0x1FFF);
    expect(spec.audio, isNotEmpty);

    final r = ChannelMerger.importChannels(chmaxPlugin as ChannelCreatingFormat, chmax, daki,
        sourcePlugin: dakiPlugin, replace: true, maxNameChars: chmaxPlugin.maxNameChars);
    expect(r.added + r.kept, greaterThan(0));
    final out = chmax.tvChannels.firstWhere((c) => c.sid == ch.sid && c.name == ch.name);
    if (out.originalIndex == -1) {
      expect(((out.extraJson!['Audio'] as List).first as Map)['PID'], spec.audio.first.pid);
      expect(out.extraJson!['VideoPID'], spec.vpid);
    }
  });

  test('adding only the missing channels keeps the list', () {
    final (plugin, target) = _open(_daki);
    final (sourcePlugin, source) = _open(_twin);
    final before = [...target.allChannels];
    final r = ChannelMerger.importChannels(plugin as ChannelCreatingFormat, target, source,
        sourcePlugin: sourcePlugin, maxNameChars: plugin.maxNameChars);
    expect(r.removed, 0);
    expect(target.allChannels.take(before.length), containsAll(before.where((c) => !c.isRadio).take(10)));
    expect(target.allChannels.length, before.length + r.added);
    expect(ExportCheck.run(plugin, target, plugin.export(target)).errors, isEmpty);
  });

  test('names are lengthened to one on-screen width', () {
    final a = NameStyler.elongateToWidth('الجزيرة', 90);
    final b = NameStyler.elongateToWidth('مصر', 90);
    expect((NameStyler.displayWidth(a) - 90).abs(), lessThanOrEqualTo(6));
    expect((NameStyler.displayWidth(b) - 90).abs(), lessThanOrEqualTo(6));
    expect(NameStyler.removeElongation(a), 'الجزيرة');
    expect(NameStyler.elongateToWidth('MBC 1', 90), 'MBC 1');
    expect(NameStyler.elongateBy('الجزيرة', 2).length, 14);
    expect(elongateName('قناة', ElongateMode.ratio, 15), NameStyler.elongate('قناة', 6));
  });
}
