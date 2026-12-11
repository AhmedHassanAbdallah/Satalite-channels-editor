import 'dart:typed_data';

import '../merge/channel_merger.dart';
import '../models/receiver_database.dart';
import '../satellites/satellite_groups.dart';

/// The master list (القائمة الأساسية) to and from files: taking it from an
/// open file with each channel's satellite, PIDs and stream types, and
/// putting it into an open file.
class MasterListImport {
  MasterListImport._();

  /// Every channel of [db] (TV, then radio) as a master list entry. With a
  /// [plugin] that describes its records ([ChannelDescribingFormat]) the
  /// entries also keep audio PIDs and stream types.
  static List<MasterListEntry> entriesFrom(ReceiverDatabase db, {Object? plugin}) {
    final out = <MasterListEntry>[];
    for (final ch in db.allChannels) {
      final tp = db.findTransponder(ch.tpId);
      if (tp == null) continue;
      final sat = db.satelliteById(tp.satId);
      final spec = plugin is ChannelDescribingFormat ? plugin.describeChannel(db, ch) : basicChannelSpec(ch);
      out.add(MasterListEntry(
        targetOrder: out.length + 1,
        customName: ch.name,
        frequencyMhz: tp.frequencyMhz,
        polarity: tp.polarity,
        symbolRate: tp.symbolRate,
        sid: ch.sid > 0 ? ch.sid : null,
        isRadio: ch.isRadio,
        satelliteName: sat?.name.trim(),
        satellitePosition: sat == null ? null : sat.orbitalPosition ?? SatelliteGrouping.positionFromName(sat.name),
        details: spec,
      ));
    }
    return out;
  }

  /// The list as a channel file of its own, for [ChannelMerger.importChannels].
  /// Entries without a satellite (typed by hand, or saved by older versions)
  /// sit on satellite -1: they can match channels the file has, but cannot be
  /// made.
  static (ReceiverDatabase, ChannelDescribingFormat) asDatabase(List<MasterListEntry> entries) {
    final sorted = [...entries]..sort((a, b) => a.targetOrder.compareTo(b.targetOrder));
    final sats = <String, Satellite>{};
    final tps = <String, Transponder>{};
    final tv = <Channel>[], radio = <Channel>[];
    final specs = <Channel, NewChannelSpec>{};
    for (final e in sorted) {
      var satId = -1;
      final name = e.satelliteName?.trim() ?? '';
      if (name.isNotEmpty || e.satellitePosition != null) {
        final key = '$name|${e.satellitePosition}';
        satId = (sats[key] ??= Satellite(
          id: sats.length,
          name: name,
          rawBytes: Uint8List(0),
          orbitalPosition: e.satellitePosition,
        ))
            .id;
      }
      final tKey = '$satId|${e.frequencyMhz}|${e.polarity.name}|${e.symbolRate}';
      final tp = tps[tKey] ??= Transponder(
        id: tps.length,
        satId: satId,
        frequencyMhz: e.frequencyMhz,
        symbolRate: e.symbolRate,
        polarity: e.polarity,
        flags: 0,
        rawRecord: Uint8List(0),
      );
      final d = e.details;
      final ch = Channel(
        originalIndex: -1,
        name: e.customName,
        vpid: d?.vpid ?? 0,
        pcrPid: d?.pcrPid ?? 0,
        sid: e.sid ?? d?.sid ?? 0,
        pmtPid: d?.pmtPid ?? 0,
        tpId: tp.id,
        isRadio: e.isRadio,
        rawRecord: Uint8List(0),
        scrambled: d?.scrambled,
      );
      if (d != null) specs[ch] = d;
      (e.isRadio ? radio : tv).add(ch);
    }
    final db = ReceiverDatabase(
      formatId: 'master_list',
      formatLabel: 'قائمتي الأساسية',
      sourceFileName: 'master_list',
      rawFileHeader: Uint8List(0),
      satellites: sats.values.toList(),
      transponders: tps.values.toList(),
      tvChannels: tv,
      radioChannels: radio,
      rawTailSection: Uint8List(0),
    );
    return (db, _Describer(specs));
  }

  /// Puts the master list into [db]. [replaceAll]: the file keeps only the
  /// list's channels (the ones it has, renamed, and new ones), in the list's
  /// order. Otherwise the list's channels come first in its order, each
  /// replacing the file's channel with the same data, and the file's other
  /// channels follow. Missing satellites and transponders are added where
  /// the format can.
  static ConvertReport run(ReceiverFormatPlugin plugin, ReceiverDatabase db, List<MasterListEntry> entries,
      {required bool replaceAll, int? maxNameChars}) {
    final (source, describer) = asDatabase(entries);
    return ChannelMerger.importChannels(
      plugin,
      db,
      source,
      sourcePlugin: describer,
      replace: true,
      keepOthers: !replaceAll,
      addSatellites: true,
      maxNameChars: maxNameChars ?? plugin.maxNameChars,
    );
  }

  // ---------------------------------------------------------------- storage

  static Map<String, Object?> detailsToJson(NewChannelSpec d) => {
        'sid': d.sid,
        if (d.vpid != null) 'v': d.vpid,
        if (d.video != null) 'vt': d.video!.name,
        'a': [
          for (final a in d.audio) {'p': a.pid, 'c': a.codec.name, if (a.language != null) 'l': a.language},
        ],
        if (d.pcrPid != null) 'pcr': d.pcrPid,
        if (d.pmtPid != null) 'pmt': d.pmtPid,
        if (d.teletextPid != null) 'ttx': d.teletextPid,
        if (d.scrambled) 'ca': 1,
        if (d.tsid != null) 'ts': d.tsid,
        if (d.networkId != null) 'on': d.networkId,
        if (d.provider.isNotEmpty) 'pr': d.provider,
      };

  static NewChannelSpec? detailsFromJson(Object? j, {required String name, required bool isRadio}) {
    if (j is! Map) return null;
    int? i(Object? v) => v is num ? v.toInt() : null;
    T? byName<T extends Enum>(List<T> values, Object? v) {
      for (final x in values) {
        if (x.name == v) return x;
      }
      return null;
    }

    return NewChannelSpec(
      name: name,
      isRadio: isRadio,
      sid: i(j['sid']) ?? 0,
      vpid: i(j['v']),
      video: byName(VideoCodec.values, j['vt']),
      audio: [
        for (final a in (j['a'] is List ? j['a'] as List : const []))
          if (a is Map && i(a['p']) != null)
            NewAudioTrack(i(a['p'])!,
                codec: byName(AudioCodec.values, a['c']) ?? AudioCodec.mpeg, language: a['l'] as String?),
      ],
      pcrPid: i(j['pcr']),
      pmtPid: i(j['pmt']),
      teletextPid: i(j['ttx']),
      scrambled: j['ca'] == 1,
      tsid: i(j['ts']),
      networkId: i(j['on']),
      provider: j['pr'] is String ? j['pr'] as String : '',
    );
  }
}

class _Describer implements ChannelDescribingFormat {
  final Map<Channel, NewChannelSpec> specs;

  const _Describer(this.specs);

  @override
  NewChannelSpec describeChannel(ReceiverDatabase db, Channel ch) => specs[ch] ?? basicChannelSpec(ch);
}
