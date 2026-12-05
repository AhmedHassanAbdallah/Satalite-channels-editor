import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/core/satellites/satellite_groups.dart';
import 'package:sat_master_editor/core/sync/kingofsat.dart';
import 'package:sat_master_editor/core/sync/missing_channels.dart';
import 'package:sat_master_editor/core/tools/export_check.dart';
import 'package:sat_master_editor/plugins/chmax/chmax_chl_parser.dart';
import 'package:sat_master_editor/plugins/registry.dart';
import 'package:sat_master_editor/plugins/sunplus/sunplus_db15s_parser.dart';
import 'package:sat_master_editor/ui/kingofsat_screen.dart';

/// Shaped like en.kingofsat.net/pos-7W (one transponder header, stream
/// summary and channel table per frequency).
String _tpBlock(String freq, String sr, String nidTsid, List<String> rows, {String sat = 'Nilesat 201'}) => '''
<table class="frequencies-table frq kos-frequency-header "> <tr data-frequency-id="1" class="frequency-row">
<td class="pos" dir="ltr">7.0&deg;W</td> <td><a class="bld">$sat</a> <img src="/action_collapse.gif" id="im4"><span class="nbc">2</span> </td>
<td class="bld">$freq</td><td class="w3-hide-small"><a class="bld" href="tp1">A5</a></td><td class="w3-hide-small"><a class="bld">MENA</a></td>
<td class="standard-cell"><span class="dvbs kos-standard-dvbs">DVB-S2</span></td><td>8PSK</td><td><a class="bld">$sr</a></td><td><a class="bld">3/4</a></td>
<td class="w3-hide-small">&nbsp;</td><td class="stream-date w3-hide-small">2026-12-04</td> </tr></table>
<div id="m4" class="frequency-details"> <table class="frq kos-stream-summary"><tr><td class="stream-type"><b>Transport Stream</b></td>
<td class="stream-bitrate">44.4 Mb/s</td><td class="stream-network"></td><td class="stream-nidtid w3-hide-small">$nidTsid</td><td></td></tr></table>
<table class="fl kos-channel-table"> <tr bgcolor="#adaaaa"> <td class="vrd"></td> <td class="ch">Name</td><td>Country</td><td>Category</td><td>Packages</td><td>Encryption</td><td>SID</td><td>VPID</td><td>Audio</td><td>PMT</td><td>PCR</td><td>TXT</td><td></td></tr>
${rows.join('\n')}
</table></div>
''';

String _row(String name, int sid, String vpid, String audio, int pmt, String pcr,
        {String enc = 'Clear', String pkg = 'Nilesat', String genre = 'News'}) =>
    '''<tr data-channel-id="10"> <td class="vrd "><a href="/jpg/x.jpg"><img SRC="/zap.gif"></a></td>
<td class="ch"> <a title="Id: $name" class="A3">$name</a> </td> <td class="w3-hide-small pays">Egypt</td>
<td class="w3-hide-small genre">$genre</td> <td class="w3-hide-small bq">$pkg </td>
<td class=""><span class="encryption-label">$enc</span></td> <td class="s">$sid</td>
<td class="w3-hide-small vpid">$vpid</td> <td class="audio ">$audio</td>
<td class="w3-hide-small pid">$pmt&nbsp;</td> <td class="w3-hide-small pid">$pcr&nbsp;</td> <td class="w3-hide-small pid">&nbsp;</td>
<td class="maj"><span class="update-label"><a ">2025-04-12</a></span></td></tr>''';

final _tvPage = '<html><body>${_tpBlock('11372.70 H', '27500', 'NID 2048 - TSID 201', [
      _row(
          'Al Nahar Drama',
          201,
          '<span class="mpeg4">2201</span> <a title="High Definition"><img src="/hd.gif"></a> ',
          '2202<a title="Arabic"> <font color="blue">ara</font></a><br>2203<a title="AC3 (Dolby Digital 5.1)"><img src="/dd51.gif"></a><a title="English"> <font color="blue">eng</font></a>',
          301,
          '2201'),
      _row('Sada El Balad &amp; More', 202, '<span class="">2211</span>', '2212 aac', 302, '2211'),
      _row('beIN Test', 203, '<span class="mpeg4">2221</span>', '2222', 303, '2221',
          enc: 'Nagravision 3<br />VeriMatrix'),
      _row('Radio on TV page', 204, '&nbsp;', '2232', 304, '2232'),
    ])}${_tpBlock('10719.10 V', '27500', 'NID  - TSID ', [], sat: 'Eutelsat 7 West A')}</body></html>';

final _radioPage = '<html>${_tpBlock('11372.70 H', '27500', 'NID 2048 - TSID 201', [
      _row('Radio on TV page', 204, '&nbsp;', '2232', 304, '2232'),
      _row('Nogoum FM', 205, '&nbsp;', '2242<a title="Arabic"> <font color="blue">ara</font></a>', 305, '2242'),
    ])}</html>';

void main() {
  test('KingOfSat page: transponders, PIDs, codecs, encryption; radio joined once', () {
    final tv = KingOfSat.parse(_tvPage);
    expect(tv.length, 2);
    final t = tv.first;
    expect((t.satellite, t.frequency, t.frequencyMhz, t.polarityLabel, t.symbolRate),
        ('Nilesat 201', 11372.7, 11373, 'H', 27500));
    expect((t.standard, t.modulation, t.fec, t.networkId, t.tsid), ('DVB-S2', '8PSK', '3/4', 2048, 201));
    expect(tv[1].networkId, isNull);
    final drama = t.channels.first;
    expect((drama.name, drama.sid, drama.vpid, drama.video, drama.hd, drama.pmt, drama.pcr),
        ('Al Nahar Drama', 201, 2201, VideoCodec.h264, true, 301, 2201));
    expect(drama.audio.map((a) => (a.pid, a.codec, a.language)),
        [(2202, AudioCodec.mpeg, 'ara'), (2203, AudioCodec.ac3, 'eng')]);
    expect(drama.encrypted, isFalse);
    expect(drama.provider, 'Nilesat');
    final sada = t.channels[1];
    expect((sada.name, sada.video, sada.audio.single.codec), ('Sada El Balad & More', null, AudioCodec.aac));
    expect(t.channels[2].encryption, 'Nagravision 3 / VeriMatrix');
    expect(t.channels[3].radio, isTrue, reason: 'no video PID');

    final all = KingOfSat.merge(tv, KingOfSat.parse(_radioPage, radio: true));
    expect(all.first.channels.map((c) => c.sid), [201, 202, 203, 204, 205]);
    expect(all.first.channels.last.radio, isTrue);
    expect(KingOfSat.decode(KingOfSat.encode(all)).first.channels.first.audio[1].codec, AudioCodec.ac3);
  });

  test('page names of a position', () {
    expect((KingOfSat.tvPath(-7), KingOfSat.radioPath(-7)), ('pos-7W', 'radio-7.0W'));
    expect((KingOfSat.tvPath(19.2), KingOfSat.radioPath(26)), ('pos-19.2E', 'radio-26.0E'));
    expect(KingOfSat.nearest(-8.0), -8);
    expect(KingOfSat.nearest(-7.2), -7);
    expect(KingOfSat.nearest(28.2), isNull);
  });

  test('fetch reads the TV and radio pages', () async {
    final asked = <String>[];
    final client = MockClient((r) async {
      asked.add(r.url.path);
      return http.Response.bytes(
          (r.url.path.contains('radio') ? _radioPage : _tvPage).codeUnits, r.url.path.contains('none') ? 404 : 200);
    });
    final list = await KingOfSat(client: client).fetch(-7, refresh: true);
    expect(asked, ['/pos-7W', '/radio-7.0W']);
    expect(list.first.channels.length, 5);
  });

  group('adding missing channels', () {
    final db15 = File('ready_files/90% عربي إصدار 702/نايل عربى_90%_702.bin');
    final chl = File('ready_files/تشيماكس Chmax/ألفا عربي إسلامي.chl');

    for (final file in [db15, chl]) {
      test(file.path.split('/').last, () {
        final bytes = file.readAsBytesSync();
        final plugin = pluginForBytes(bytes)! as ChannelCreatingFormat;
        final p = plugin as ReceiverFormatPlugin;
        final db = p.parse(bytes, fileName: 'x');
        final nile = SatelliteGrouping.build(db).groups.firstWhere((g) => g.position != null && g.position! < -6);
        final have = db.tvChannels.firstWhere((c) {
          final tp = db.findTransponder(c.tpId);
          return tp != null && nile.satelliteIds.contains(tp.satId) && c.sid > 0;
        });
        final tp = db.findTransponder(have.tpId)!;
        final kos = [
          KosTransponder(
            satellite: 'Nilesat 201',
            frequency: tp.frequencyMhz + 0.3,
            polarity: tp.polarity,
            symbolRate: tp.symbolRate,
            channels: [
              KosChannel(name: 'Already There', sid: have.sid, vpid: have.vpid),
              const KosChannel(
                name: 'Brand New HD',
                sid: 4321,
                vpid: 1601,
                video: VideoCodec.h264,
                audio: [KosAudio(1602, language: 'ara'), KosAudio(1603, codec: AudioCodec.ac3)],
                pmt: 1600,
                pcr: 1601,
              ),
            ],
          ),
          const KosTransponder(
            satellite: 'Nilesat 301',
            frequency: 12971.5,
            polarity: Polarity.vertical,
            symbolRate: 30000,
            networkId: 1918,
            tsid: 777,
            channels: [
              KosChannel(
                  name: 'Fresh Radio', sid: 77, radio: true, audio: [KosAudio(770, codec: AudioCodec.aac)], pmt: 70),
            ],
          ),
        ];
        final missing = MissingChannels.find(db, nile.satelliteIds, kos);
        expect(missing.map((m) => m.channel.name), ['Brand New HD', 'Fresh Radio']);
        expect(missing.first.fileTransponder, tp);
        expect(missing.last.fileTransponder, isNull);

        final tvBefore = db.tvChannels.length, radioBefore = db.radioChannels.length, tps = db.transponders.length;
        final report = MissingChannels.add(plugin, db, missing, nile.satellites, maxNameChars: p.maxNameChars);
        expect((report.added, report.newTransponders, report.skipped), (2, 1, 0));
        expect(db.transponders.length, tps + 1);

        final out = p.export(db);
        final check = ExportCheck.run(p, db, out);
        expect(check.errors, isEmpty);
        expect(check.warnings, isEmpty);
        final again = p.parse(out, fileName: 'x');
        expect(again.tvChannels.length, tvBefore + 1);
        expect(again.radioChannels.length, radioBefore + 1);
        final hd = again.tvChannels.last;
        expect((hd.name, hd.sid, hd.vpid, hd.pmtPid, hd.pcrPid), ('Brand New HD', 4321, 1601, 1600, 1601));
        expect(again.findTransponder(hd.tpId)!.frequencyMhz, tp.frequencyMhz);
        final radio = again.radioChannels.last;
        expect((radio.name, radio.sid, radio.pmtPid), ('Fresh Radio', 77, 70));
        final rtp = again.findTransponder(radio.tpId)!;
        expect((rtp.frequencyMhz, rtp.polarityLabel, rtp.symbolRate), (12972, 'V', 30000));
        expect(nile.satelliteIds, contains(rtp.satId));
        expect(again.tvChannels.first.name, db.tvChannels.first.name);

        if (p is SunplusDb15sParser) {
          final l = again.formatMeta['layout'] as Db15Layout;
          final r = hd.rawRecord, b = l.chBody;
          int u(int o) => r[b + o] | r[b + o + 1] << 8;
          expect([u(20), r[b + 24], u(28), r[b + 32], r[b + 16], r[b + 8], r[b + 9] & 0x10],
              [1602, 0x03, 1603, 0x81, 0x1B, 0, 0]);
          // TSID / network id of the transponder's other channels.
          final sib = have.rawRecord;
          expect([u(4), u(6)], [sib[b + 4] | sib[b + 5] << 8, sib[b + 6] | sib[b + 7] << 8]);
          final rr = radio.rawRecord;
          expect([rr[b + 4] | rr[b + 5] << 8, rr[b + 6] | rr[b + 7] << 8, rr[b + 20] | rr[b + 21] << 8, rr[b + 24]],
              [777, 1918, 770, 0x0F]);
        } else {
          final o = hd.extraJson!;
          expect((o['VideoType'], o['TPIndex'], o['CA'], o['Hide']), ('H264', tp.id, 0, 0));
          expect(o['Audio'], [
            {'PID': 1602, 'Type': 'MPEG-1', 'Lang': 'ara', 'DolbyAC3': 0},
            {'PID': 1603, 'Type': 'AC3', 'Lang': 'Undef', 'DolbyAC3': 1},
          ]);
          expect(radio.extraJson!['TVType'], 'Radio');
        }
      });
    }
  });

  /// Every ready db15 file: a free channel rebuilt from its own fields by
  /// createChannel matches the original record outside the name, the
  /// favourites (cleared), byte +10 (per-channel flags) and the MPEG audio
  /// type (0x03/0x04, the same decoder).
  test('db15 channels rebuilt from their fields match the receiver\'s own records', () {
    var files = 0;
    for (final f in Directory('ready_files').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.bin')) continue;
      final bytes = f.readAsBytesSync();
      final p = pluginForBytes(bytes);
      if (p is! SunplusDb15sParser) continue;
      final db = p.parse(bytes, fileName: 'x');
      final l = db.formatMeta['layout'] as Db15Layout;
      if (!l.known) continue;
      files++;
      var same = 0, n = 0;
      for (final ch in [
        ...db.tvChannels.where((c) => c.scrambled == false).take(150),
        ...db.radioChannels.take(50),
      ]) {
        final rl = SunplusDb15sParser.recordLayout(ch, l);
        final b = rl.chBody, r = ch.rawRecord;
        int u(int o) => r[b + o] | r[b + o + 1] << 8;
        AudioCodec ac(int t) => switch (t) {
              0x0F => AudioCodec.aac,
              0x81 => AudioCodec.ac3,
              0x87 => AudioCodec.eac3,
              _ => AudioCodec.mpeg,
            };
        final spec = NewChannelSpec(
          name: ch.name,
          isRadio: ch.isRadio,
          sid: ch.sid,
          vpid: ch.isRadio ? null : ch.vpid,
          video: switch (r[b + 16]) { 0x1B => VideoCodec.h264, 0x24 => VideoCodec.hevc, _ => VideoCodec.mpeg2 },
          audio: [
            if (r[b + 24] != 0) NewAudioTrack(u(20), codec: ac(r[b + 24])),
            if (r[b + 32] != 0) NewAudioTrack(u(28), codec: ac(r[b + 32])),
          ],
          pcrPid: ch.pcrPid,
          pmtPid: ch.pmtPid,
          scrambled: ch.scrambled ?? false,
        );
        final made = p.createChannel(db, spec, db.transponders[ch.tpId])!.rawRecord;
        if (made.length != r.length) continue; // mixed files: the other record kind
        n++;
        final skip = {
          for (var i = rl.chNameOff; i < rl.chNameOff + rl.chNameLen; i++) i,
          if (rl.combo) ...{rl.chKindOff + 1, rl.chKindOff + 2},
          b + 8,
          b + 10,
          if (r[b + 24] == 0x04) b + 24,
          if (r[b + 32] == 0x04) b + 32,
        };
        var ok = true;
        for (var i = 0; i < r.length && ok; i++) {
          if (!skip.contains(i) && made[i] != r[i]) ok = false;
        }
        if (ok) same++;
      }
      expect(same / n, greaterThan(0.8), reason: '${f.path}: $same of $n');
    }
    expect(files, greaterThan(50));
  });

  testWidgets('screen: fetch, free channels picked, encrypted hidden, pick returned', (tester) async {
    final bytes = File('ready_files/90% عربي إصدار 702/نايل عربى_90%_702.bin').readAsBytesSync();
    final p = pluginForBytes(bytes)!;
    final db = p.parse(bytes, fileName: 'x');
    final client = MockClient(
        (r) async => http.Response.bytes((r.url.path.contains('radio') ? _radioPage : _tvPage).codeUnits, 200));
    KingOfSatPick? pick;
    await tester.binding.setSurfaceSize(const Size(800, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async => pick = await Navigator.of(ctx).push<KingOfSatPick>(MaterialPageRoute(
                  builder: (_) => KingOfSatScreen(
                    db: db,
                    plugin: p,
                    grouping: SatelliteGrouping.build(db),
                    source: KingOfSat(client: client),
                  ),
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('نايل سات 7 غرب'), findsOneWidget);
    await tester.tap(find.text('هات القنوات الناقصة'));
    for (var i = 0; i < 20 && find.text('Al Nahar Drama').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Al Nahar Drama'), findsOneWidget);
    expect(find.text('Nogoum FM'), findsOneWidget);
    expect(find.text('4 قناة مش في ملفك'), findsOneWidget);
    expect(find.text('beIN Test'), findsNothing, reason: 'free channels only by default');
    await tester.tap(find.widgetWithText(FilterChip, 'المفتوحة بس'));
    await tester.pumpAndSettle();
    expect(find.text('beIN Test'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'المفتوحة بس'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ضيف 4 قناة'));
    await tester.pumpAndSettle();
    expect(pick, isNotNull);
    expect(pick!.channels.map((m) => m.channel.name), containsAll(['Al Nahar Drama', 'Nogoum FM']));
    expect(pick!.channels.any((m) => m.channel.encrypted), isFalse);
    expect(pick!.arabic, isTrue);
  });

  test('found again when the SID changed but the name or video PID is on the transponder', () {
    final bytes = File('ready_files/90% عربي إصدار 702/نايل عربى_90%_702.bin').readAsBytesSync();
    final p = pluginForBytes(bytes)!;
    final db = p.parse(bytes, fileName: 'x');
    final ch = db.tvChannels.firstWhere((c) => c.vpid > 0 && c.vpid < 0x1FFF);
    final tp = db.findTransponder(ch.tpId)!;
    KosTransponder at(List<KosChannel> chs) => KosTransponder(
          satellite: 'Nilesat 201',
          frequency: tp.frequencyMhz.toDouble(),
          polarity: tp.polarity,
          symbolRate: tp.symbolRate,
          channels: chs,
        );
    final ids = {tp.satId};
    expect(
        MissingChannels.find(db, ids, [
          at([KosChannel(name: 'X', sid: 60001, vpid: ch.vpid)])
        ]),
        isEmpty);
    expect(
        MissingChannels.find(db, ids, [
          at([KosChannel(name: ch.name, sid: 60001, vpid: 7777)])
        ]),
        isEmpty);
    expect(
        MissingChannels.find(db, ids, [
          at([const KosChannel(name: 'X', sid: 60001, vpid: 7777)])
        ]).length,
        1);
    expect(MissingChannels.recognise(db, db.satellites, [at(const [])]), isEmpty,
        reason: 'one transponder is not enough');
  });

  test('KingOfSat names fit Latin tables', () {
    expect(MissingChannels.plainName('Ennahar TV Algérie'), 'Ennahar TV Algerie');
    expect(MissingChannels.plainName('Ça Rentre – Télé  Straße'), 'Ca Rentre - Tele Strasse');
    expect(MissingChannels.plainName('Al Jazeera ★ HD'), 'Al Jazeera HD');
    expect(MissingChannels.plainName('TWR Arabic إذاعة'), 'TWR Arabic إذاعة');
  });

  test('GX and Gold Menu: SID and PMT read from their verified places', () {
    Map<(int, int), int> sids(String path) {
      final bytes = File(path).readAsBytesSync();
      final db = pluginForBytes(bytes)!.parse(bytes, fileName: 'x');
      return {for (final c in db.allChannels) (c.vpid, c.pmtPid): c.sid};
    }

    double agree(Map<(int, int), int> a, Map<(int, int), int> b) {
      final shared = a.keys.where(b.containsKey).toList();
      expect(shared.length, greaterThan(300));
      return shared.where((k) => a[k] == b[k]).length / shared.length;
    }

    final chmax = sids('ready_files/تشيماكس Chmax/chmax_0 عربى.chl');
    final db15 = sids('ready_files/90% عربي إصدار 702/نايل عربى_90%_702.bin');
    expect(agree(sids('ready_files/جي إكس H8-H9-H10 ميني XR/H 10 نايل عربى/GX6605H_DatabaseV66.05_1.sdx'), chmax),
        greaterThan(0.85),
        reason: 'two lists of different dates; with SID and PMT swapped almost none agree');
    expect(agree(sids('ready_files/المنيو الذهبي Gold Menu/نايل عربى_SIPDB_Menu_T.bin'), db15), greaterThan(0.95));
  });

  test('formats without verified channel records are not offered channel creation', () {
    expect(ChmaxChlParser(), isA<ChannelCreatingFormat>());
    expect(SunplusDb15sParser(), isA<ChannelCreatingFormat>());
    for (final p in receiverPlugins) {
      if (p is ChannelCreatingFormat) expect(p, anyOf(isA<ChmaxChlParser>(), isA<SunplusDb15sParser>()));
    }
    expect(Uint8List(0), isEmpty);
  });
}
