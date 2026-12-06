import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:arzoqi_sat/core/merge/channel_merger.dart';
import 'package:arzoqi_sat/core/models/receiver_database.dart';
import 'package:arzoqi_sat/core/tools/export_check.dart';
import 'package:arzoqi_sat/plugins/enigma2/lamedb_reader.dart';
import 'package:arzoqi_sat/plugins/registry.dart';

const _daki = 'ready_files/صن بلص داكي/داكي عربي إسلامي.bin';

/// Nilesat channels of the Daki list written as lamedb v4 or v5, plus one
/// transponder and two services the list does not have.
String _lamedb(ReceiverDatabase db, {required bool v5}) {
  final tps = <Transponder>[];
  final chs = <Channel>[];
  for (final c in db.tvChannels) {
    final tp = db.findTransponder(c.tpId);
    if (tp == null || tp.satId != 0 || tps.contains(tp) || c.sid == 0) continue;
    tps.add(tp);
    chs.add(c);
    if (tps.length == 5) break;
  }
  String hex(int v, int w) => v.toRadixString(16).padLeft(w, '0');
  String ns(int i) => hex(0x0DCA0000 + i, 8);
  final b = StringBuffer(v5 ? 'eDVB services /5/\n' : 'eDVB services /4/\ntransponders\n');
  final all = [
    ...tps.map((t) => (t.frequencyMhz, t.symbolRate, t.polarity == Polarity.vertical ? 1 : 0)),
    (10999, 27500, 0)
  ];
  for (var i = 0; i < all.length; i++) {
    final (f, sr, pol) = all[i];
    final fe = '${f * 1000}:${sr * 1000}:$pol:4:-70:2:0';
    b.write(v5 ? 't:${ns(i)}:${hex(i + 1, 4)}:0001,s:$fe\n' : '${ns(i)}:${hex(i + 1, 4)}:0001\n\ts $fe\n/\n');
  }
  if (!v5) b.write('end\nservices\n');
  void service(int sid, int i, int type, String name, String extra) {
    final id = '${hex(sid, 4)}:${ns(i)}:${hex(i + 1, 4)}:0001:$type:0';
    b.write(v5 ? 's:$id,"$name",$extra\n' : '$id\n$name\n$extra\n');
  }

  for (var i = 0; i < chs.length; i++) {
    service(chs[i].sid, i, 1, 'Known ${chs[i].sid}', 'p:Test');
  }
  service(0x1234, all.length - 1, 25, 'New TV', 'p:Test,c:000300,c:010301,c:030300,C:0500');
  service(0x1235, all.length - 1, 2, 'New Radio', 'p:Test,c:010401');
  if (!v5) b.write('end\n');
  return b.toString();
}

void main() {
  for (final v5 in [false, true]) {
    test('lamedb ${v5 ? 'v5' : 'v4'} channels go into a Sunplus list', () {
      final bytes = Uint8List.fromList(File(_daki).readAsBytesSync());
      final plugin = pluginForBytes(bytes)!;
      final db = plugin.parse(bytes, fileName: 'x');
      final lame = Uint8List.fromList(utf8.encode(_lamedb(db, v5: v5)));
      expect(pluginForBytes(lame), isNull, reason: 'read only');
      expect(inspectFile(lame).title, Enigma2Lamedb.label);

      final source = Enigma2Lamedb.parse(lame)!;
      expect(source.satellites.single.orbitalPosition, -7.0);
      expect(source.tvChannels.length, 6);
      expect(source.radioChannels.single.name, 'New Radio');
      final tv = source.tvChannels.last;
      expect((tv.sid, tv.vpid, tv.pcrPid, tv.scrambled), (0x1234, 0x300, 0x300, true));

      final before = db.allChannels.length;
      final r = ChannelMerger.importChannels(plugin as ChannelCreatingFormat, db, source,
          sourcePlugin: const Enigma2Lamedb(), maxNameChars: plugin.maxNameChars);
      expect((r.kept, r.added, r.newTransponders), (5, 2, 1));
      expect(r.missingSatellites, isEmpty);
      expect(db.allChannels.length, before + 2);
      final out = plugin.export(db);
      expect(ExportCheck.run(plugin, db, out).errors, isEmpty);
      final back = plugin.parse(out, fileName: 'x');
      final made = back.tvChannels.last;
      expect((made.name, made.sid, made.vpid & 0x1FFF), ('New TV', 0x1234, 0x300));
      expect(back.radioChannels.last.name, 'New Radio');
      expect(back.findTransponder(made.tpId)!.frequencyMhz, 10999);
    });
  }
}
