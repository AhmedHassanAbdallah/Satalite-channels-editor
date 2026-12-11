import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:arzoqi_sat/core/engine/master_list_import.dart';
import 'package:arzoqi_sat/core/models/receiver_database.dart';
import 'package:arzoqi_sat/core/tools/export_check.dart';
import 'package:arzoqi_sat/plugins/registry.dart';

(ReceiverFormatPlugin, ReceiverDatabase) _open(String path) {
  final bytes = Uint8List.fromList(File(path).readAsBytesSync());
  final p = pluginForBytes(bytes)!;
  return (p, p.parse(bytes, fileName: path.split('/').last));
}

const _daki = 'ready_files/صن بلص داكي/داكي عربي إسلامي.bin';
const _twin = 'ready_files/توين 4000/تحديث 5 ديسمبر/توين 4000 ثابت عربي.db';
const _chmax = 'ready_files/تشيماكس Chmax/ألفا عربي إسلامي.chl';

/// A small master list: some channels of [path] (TV and radio), renamed.
List<MasterListEntry> _master(String path, {int tv = 40, int radio = 5}) {
  final (p, db) = _open(path);
  final all = MasterListImport.entriesFrom(db, plugin: p);
  final pick = [...all.where((e) => !e.isRadio).take(tv), ...all.where((e) => e.isRadio).take(radio)];
  return [
    for (var i = 0; i < pick.length; i++)
      MasterListEntry(
        targetOrder: i + 1,
        customName: 'قناتي ${i + 1}',
        frequencyMhz: pick[i].frequencyMhz,
        polarity: pick[i].polarity,
        symbolRate: pick[i].symbolRate,
        sid: pick[i].sid,
        isRadio: pick[i].isRadio,
        satelliteName: pick[i].satelliteName,
        satellitePosition: pick[i].satellitePosition,
        details: pick[i].details,
      ),
  ];
}

void _checkExport(ReceiverFormatPlugin p, ReceiverDatabase db) {
  final bytes = p.export(db);
  expect(ExportCheck.run(p, db, bytes).errors, isEmpty);
}

void main() {
  test('entries keep satellite, kind and PIDs (and survive storage)', () {
    final (p, db) = _open(_daki);
    final e = MasterListImport.entriesFrom(db, plugin: p);
    expect(e.length, db.tvChannels.length + db.radioChannels.length);
    expect(e.where((x) => x.isRadio).length, db.radioChannels.length);
    final first = e.firstWhere((x) => x.details!.audio.isNotEmpty);
    expect(first.satelliteName, isNotEmpty);
    final back = MasterListImport.detailsFromJson(MasterListImport.detailsToJson(first.details!),
        name: first.customName, isRadio: first.isRadio)!;
    expect(back.vpid, first.details!.vpid);
    expect(back.audio.first.pid, first.details!.audio.first.pid);
    expect(back.audio.first.codec, first.details!.audio.first.codec);
    expect(back.pmtPid, first.details!.pmtPid);
    expect(back.scrambled, first.details!.scrambled);
  });

  test('«امسح الأول»: the file holds only the list, in its order', () {
    final master = _master(_twin);
    final (p, db) = _open(_daki);
    final r = MasterListImport.run(p, db, master, replaceAll: true);
    expect(r.refused, 0);
    expect(db.tvChannels.length + db.radioChannels.length, r.added + r.kept);
    expect(r.added + r.kept, greaterThanOrEqualTo(master.length - 2)); // the Twin list repeats a few
    expect(db.tvChannels.first.name, 'قناتي 1');
    expect(db.radioChannels, isNotEmpty);
    _checkExport(p, db);
  });

  test('«استبدل المتشابه»: the list first, the file\'s other channels after', () {
    final master = _master(_daki, tv: 30, radio: 3);
    final (p, db) = _open(_daki);
    final before = db.tvChannels.length + db.radioChannels.length;
    final r = MasterListImport.run(p, db, master, replaceAll: false);
    expect(r.kept, master.length);
    expect(r.added, 0);
    expect(r.removed, 0);
    expect(db.tvChannels.length + db.radioChannels.length, before);
    expect([for (final c in db.tvChannels.take(30)) c.name], [for (var i = 1; i <= 30; i++) 'قناتي $i']);
    expect(db.radioChannels.first.name, 'قناتي 31');
    _checkExport(p, db);

    // From another type: missing channels are made, the rest stays.
    final (p2, db2) = _open(_chmax);
    final before2 = db2.tvChannels.length + db2.radioChannels.length;
    final r2 = MasterListImport.run(p2, db2, _master(_twin), replaceAll: false);
    expect(db2.tvChannels.length + db2.radioChannels.length, before2 + r2.added);
    expect(db2.tvChannels.first.name, 'قناتي 1');
    _checkExport(p2, db2);
  });

  test('missing satellites are added (db15 36-byte records, Chmax)', () {
    for (final path in [_daki, _chmax]) {
      final master = [
        for (final e in _master(_daki, tv: 10, radio: 0))
          MasterListEntry(
            targetOrder: e.targetOrder,
            customName: e.customName,
            frequencyMhz: 10000 + 7 * e.targetOrder, // frequencies no list uses
            polarity: e.polarity,
            symbolRate: e.symbolRate,
            sid: (e.sid ?? 0) + 7000,
            satelliteName: 'Test Sat',
            satellitePosition: -160.5, // no list has a satellite there
            details: e.details,
          ),
      ];
      final (p, db) = _open(path);
      final sats = db.satellites.length;
      final r = MasterListImport.run(p, db, master, replaceAll: false);
      expect(r.newSatellites, 1, reason: path);
      expect(r.added, 10, reason: path);
      final bytes = p.export(db);
      expect(ExportCheck.run(p, db, bytes).errors, isEmpty);
      final back = p.parse(bytes, fileName: 'x');
      expect(back.satellites.length, sats + 1);
      expect(back.satellites.last.name, 'Test Sat');
      expect(back.satellites.last.orbitalPosition, -160.5);
      final ch = back.tvChannels.firstWhere((c) => c.name == 'قناتي 1');
      expect(back.satelliteOfChannel(ch)!.name, 'Test Sat');
    }
  });

  test('a file that takes no new channels: matched ones only, transponders added', () {
    final master = _master(_daki, tv: 20, radio: 0);
    final (p, db) = _open(_twin);
    final r = MasterListImport.run(p, db, master, replaceAll: true);
    expect(r.added, 0);
    expect(db.tvChannels.length, r.kept);
    expect(r.kept + r.refused + r.missingSatellites.values.fold(0, (a, b) => a + b), master.length);
    _checkExport(p, db);
  });

  test('entries without data (typed by hand) only match', () {
    final (p, db) = _open(_daki);
    final tp = db.findTransponder(db.tvChannels[5].tpId)!;
    final master = [
      MasterListEntry(
          targetOrder: 1,
          customName: 'بإيدي',
          frequencyMhz: tp.frequencyMhz,
          polarity: tp.polarity,
          symbolRate: tp.symbolRate,
          sid: db.tvChannels[5].sid),
      const MasterListEntry(
          targetOrder: 2, customName: 'مش موجودة', frequencyMhz: 12345, polarity: Polarity.vertical, symbolRate: 27500),
    ];
    final r = MasterListImport.run(p, db, master, replaceAll: false);
    expect(r.kept, 1);
    expect(r.added, 0);
    expect(r.missingSatellites['?'], 1);
    expect(db.tvChannels.first.name, 'بإيدي');
  });
}
