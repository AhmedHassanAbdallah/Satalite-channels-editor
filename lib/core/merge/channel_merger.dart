import '../models/receiver_database.dart';
import '../tools/list_tools.dart';

class MergeReport {
  /// Channels copied into the list.
  final int added;

  /// Channels the list already had (same satellite, frequency, polarity and
  /// SID, or the same name when there is no SID).
  final int duplicates;

  /// Transponders added for copied channels.
  final int newTransponders;

  /// Channels left out because the list has no such satellite, by name.
  final Map<String, int> missingSatellites;

  /// Channels left out because their transponder is unknown.
  final int unknownTransponder;

  const MergeReport({
    required this.added,
    required this.duplicates,
    required this.newTransponders,
    required this.missingSatellites,
    required this.unknownTransponder,
  });

  int get skipped => missingSatellites.values.fold(0, (a, b) => a + b) + unknownTransponder;
}

/// What [ChannelMerger.importChannels] did.
class ConvertReport {
  /// New records made for channels the list did not have.
  final int added;

  /// Channels the list already had.
  final int kept;

  /// Channels dropped because the other file does not have them (replace).
  final int removed;
  final int newTransponders;
  final Map<String, int> missingSatellites;
  final int unknownTransponder;

  /// Channels the format could not make (no channel of that kind to copy,
  /// or a format that takes no new channels).
  final int refused;

  /// Satellites added to the list ([ChannelMerger.importChannels] with
  /// `addSatellites`).
  final int newSatellites;

  const ConvertReport({
    required this.added,
    required this.kept,
    required this.removed,
    required this.newTransponders,
    required this.missingSatellites,
    required this.unknownTransponder,
    required this.refused,
    this.newSatellites = 0,
  });

  int get skipped => missingSatellites.values.fold(0, (a, b) => a + b) + unknownTransponder + refused;
}

/// Adds the channels of [source] that [target] does not have yet, at the end
/// of its TV and radio lists. [target]'s own records are not touched; copied
/// channels keep every byte of their record except the transponder reference.
class ChannelMerger {
  ChannelMerger._();

  static MergeReport merge(ChannelMergingFormat plugin, ReceiverDatabase target, ReceiverDatabase source) {
    final blocker = plugin.mergeBlocker(target, source);
    if (blocker != null) throw FormatException(blocker);

    final satMap = <int, int>{};
    for (final s in source.satellites) {
      final t = _matchSatellite(target, s);
      if (t != null) satMap[s.id] = t.id;
    }
    final seen = {for (final c in target.allChannels) ListTools.serviceKey(target, c)};
    final tpCache = <Transponder, Transponder>{};
    final missing = <String, int>{};
    var added = 0, dups = 0, newTps = 0, unknownTp = 0;

    for (final ch in source.allChannels) {
      final stp = source.findTransponder(ch.tpId);
      if (stp == null) {
        unknownTp++;
        continue;
      }
      final satId = stp.satId < 0 ? -1 : satMap[stp.satId];
      if (satId == null) {
        final name = source.satelliteById(stp.satId)?.name.trim() ?? '?';
        missing[name] = (missing[name] ?? 0) + 1;
        continue;
      }
      var ttp = tpCache[stp] ?? _matchTransponder(target, satId, stp);
      final key = _key(ch, ttp == null ? null : (satId, ttp.frequencyMhz, ttp.polarityLabel));
      if (ttp != null && seen.contains(key)) {
        dups++;
        continue;
      }
      if (ttp == null) {
        ttp = plugin.addTransponder(target, satId, stp.frequencyMhz, stp.symbolRate, stp.polarity);
        newTps++;
      }
      tpCache[stp] = ttp;
      final copy = plugin.adoptChannel(target, source, ch, ttp);
      seen.add(ListTools.serviceKey(target, copy));
      (ch.isRadio ? target.radioChannels : target.tvChannels).add(copy);
      added++;
    }
    return MergeReport(
      added: added,
      duplicates: dups,
      newTransponders: newTps,
      missingSatellites: missing,
      unknownTransponder: unknownTp,
    );
  }

  /// Copies the channels of [source], a file of any type, into [target] as
  /// new records made by [plugin] from [target]'s own channels
  /// ([ChannelCreatingFormat.createChannel]): SID, PIDs, stream types and
  /// encryption come from the source ([ChannelDescribingFormat] when
  /// [sourcePlugin] has one), missing transponders are added.
  ///
  /// [replace]: the list becomes the source's list (a conversion): channels
  /// [target] already has are kept (renamed as in the source), the others
  /// are dropped, and both lists follow the source's order. Otherwise only
  /// new channels are added at the end.
  ///
  /// [keepOthers] (with [replace]): the target's other channels are not
  /// dropped but follow the source's channels, in their own order.
  /// [addSatellites]: source satellites the target lacks are added when the
  /// plugin can store them ([SatelliteAddingFormat], position known).
  /// A [plugin] that cannot make channels ([ChannelCreatingFormat]) only
  /// keeps, renames and orders the channels it has; new transponders are
  /// still added when it can ([TransponderAddingFormat]), so a scan finds
  /// the rest.
  static ConvertReport importChannels(
    Object plugin,
    ReceiverDatabase target,
    ReceiverDatabase source, {
    Object? sourcePlugin,
    bool replace = false,
    bool keepOthers = false,
    bool addSatellites = false,
    int maxNameChars = 40,
  }) {
    final creator = plugin is ChannelCreatingFormat ? plugin : null;
    final tpAdder = plugin is TransponderAddingFormat ? plugin : null;
    final satMap = <int, int>{};
    final freqs = <String, List<int>>{};
    for (final t in target.transponders) {
      (freqs['${t.satId}|${t.polarityLabel}'] ??= []).add(t.frequencyMhz);
    }
    for (final s in source.satellites) {
      // Files of other types spell satellites differently: the same name,
      // else the one that shares the most transponders (Nilesat and Eutelsat
      // share 7°W), else the same position.
      final t = _matchSatellite(target, s, byPosition: false) ??
          _matchByTransponders(target, source, s, freqs) ??
          _matchSatellite(target, s);
      if (t != null) satMap[s.id] = t.id;
    }
    var newSats = 0;
    if (addSatellites && plugin is SatelliteAddingFormat) {
      final usedSats = {for (final c in source.allChannels) source.findTransponder(c.tpId)?.satId};
      for (final s in source.satellites) {
        final pos = s.orbitalPosition;
        if (satMap.containsKey(s.id) || pos == null || !usedSats.contains(s.id) || s.name.trim().isEmpty) continue;
        final added = plugin.addSatellite(target, s.name, pos);
        if (added == null) continue;
        satMap[s.id] = added.id;
        newSats++;
      }
    }

    // The target's channels by kind, polarity and SID (by name when there is
    // no SID); the frequency may differ by 2 MHz between files.
    final existing = <String, List<(int, int, Channel)>>{};
    String idKey(Channel c, Transponder? tp) => c.sid > 0 && tp != null
        ? '${c.isRadio ? 'R' : 'T'}|${tp.polarityLabel}|${c.sid}'
        : '${c.isRadio ? 'R' : 'T'}|n|${ListTools.nameKey(c.name)}';
    for (final c in target.allChannels) {
      final tp = target.findTransponder(c.tpId);
      (existing[idKey(c, tp)] ??= []).add((tp?.satId ?? -1, tp?.frequencyMhz ?? -1, c));
    }
    final tpCache = <Transponder, Transponder>{};
    final missing = <String, int>{};
    final newTv = <Channel>[], newRadio = <Channel>[];
    final used = <Channel>{};
    var added = 0, kept = 0, newTps = 0, unknownTp = 0, refused = 0;
    String cut(String n) => n.length > maxNameChars ? n.substring(0, maxNameChars).trimRight() : n;

    for (final ch in source.allChannels) {
      final stp = source.findTransponder(ch.tpId);
      if (stp == null) {
        unknownTp++;
        continue;
      }
      final satId = stp.satId < 0 ? null : satMap[stp.satId];
      // The channel in the target: on the matched satellite first.
      final found = [
        for (final (sat, freq, c) in existing[idKey(ch, stp)] ?? const <(int, int, Channel)>[])
          if (ch.sid <= 0 || (freq - stp.frequencyMhz).abs() <= 2) (sat == satId ? 0 : 1, c),
      ]..sort((a, b) => a.$1 - b.$1);
      final have = found.isEmpty ? null : found.first.$2;
      Channel? result;
      Transponder? ttp;
      if (have != null && !used.contains(have)) {
        if (replace && ch.name.trim().isNotEmpty) have.name = cut(ch.name);
        result = have;
        kept++;
      } else if (have != null) {
        continue; // the source lists the channel twice
      } else if (satId == null) {
        final name = source.satelliteById(stp.satId)?.name.trim() ?? '?';
        missing[name] = (missing[name] ?? 0) + 1;
        continue;
      } else {
        ttp = tpCache[stp] ?? _matchTransponder(target, satId, stp);
        if (ttp == null) {
          if (tpAdder == null) {
            refused++;
            continue;
          }
          ttp = tpAdder.addTransponder(target, satId, stp.frequencyMhz, stp.symbolRate, stp.polarity);
          tpCache[stp] = ttp;
          newTps++;
        }
        if (creator == null) {
          refused++;
          continue;
        }
        final described =
            sourcePlugin is ChannelDescribingFormat ? sourcePlugin.describeChannel(source, ch) : basicChannelSpec(ch);
        final spec = NewChannelSpec(
          name: cut(ch.name),
          isRadio: ch.isRadio,
          sid: described.sid,
          vpid: described.vpid,
          video: described.video,
          audio: described.audio,
          pcrPid: described.pcrPid,
          pmtPid: described.pmtPid,
          teletextPid: described.teletextPid,
          scrambled: described.scrambled,
          tsid: described.tsid,
          networkId: described.networkId,
          provider: described.provider,
        );
        result = creator.createChannel(target, spec, ttp);
        if (result == null) {
          refused++;
          continue;
        }
        added++;
        tpCache[stp] = ttp;
        if (!replace) (result.isRadio ? target.radioChannels : target.tvChannels).add(result);
      }
      used.add(result);
      if (replace) (result.isRadio ? newRadio : newTv).add(result);
    }
    var removed = 0;
    if (replace && used.isNotEmpty) {
      if (keepOthers) {
        newTv.addAll(target.tvChannels.where((c) => !used.contains(c)));
        newRadio.addAll(target.radioChannels.where((c) => !used.contains(c)));
      } else {
        removed = target.removeChannels({...target.allChannels.where((c) => !used.contains(c))});
      }
      target.tvChannels
        ..clear()
        ..addAll(newTv);
      target.radioChannels
        ..clear()
        ..addAll(newRadio);
    }
    return ConvertReport(
      added: added,
      kept: kept,
      removed: removed,
      newTransponders: newTps,
      missingSatellites: missing,
      unknownTransponder: unknownTp,
      refused: refused,
      newSatellites: newSats,
    );
  }

  /// Same key as [ListTools.serviceKey] for a channel on (satellite,
  /// frequency, polarity) of the target list.
  static String _key(Channel ch, (int, int, String)? where) {
    final w = where == null ? '?' : '${where.$1}|${where.$2}|${where.$3}';
    if (where != null && ch.sid > 0) return '${ch.isRadio ? 'R' : 'T'}|$w|${ch.sid}';
    return '${ch.isRadio ? 'R' : 'T'}|$w|n|${ListTools.nameKey(ch.name)}';
  }

  /// The target satellite with the same name, or else at the same orbital
  /// position and band (Nilesat and Eutelsat share 7°W, so names come first).
  static Satellite? _matchSatellite(ReceiverDatabase target, Satellite s, {bool byPosition = true}) {
    final key = _satKey(s.name);
    if (key.isNotEmpty) {
      for (final t in target.satellites) {
        if (_satKey(t.name) == key) return t;
      }
    }
    final pos = s.orbitalPosition;
    if (pos != null && byPosition) {
      for (final t in target.satellites) {
        final tp = t.orbitalPosition;
        if (tp != null && (tp - pos).abs() < 0.2 && _sameBand(t.name, s.name)) return t;
      }
    }
    return null;
  }

  /// The target satellite with most of [s]'s transponders (same polarity,
  /// within 2 MHz): at least 3 of them and a third of [s]'s.
  static Satellite? _matchByTransponders(
      ReceiverDatabase target, ReceiverDatabase source, Satellite s, Map<String, List<int>> freqs) {
    final mine = source.transponders.where((t) => t.satId == s.id).toList();
    if (mine.isEmpty) return null;
    Satellite? best;
    var bestCount = 0;
    for (final t in target.satellites) {
      var n = 0;
      for (final tp in mine) {
        final list = freqs['${t.id}|${tp.polarityLabel}'];
        if (list != null && list.any((f) => (f - tp.frequencyMhz).abs() <= 2)) n++;
      }
      if (n > bestCount) {
        best = t;
        bestCount = n;
      }
    }
    return bestCount >= 3 && bestCount * 3 >= mine.length ? best : null;
  }

  static String _satKey(String name) => name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9؀-ۿ.]'), '');

  /// C band and Ku band of one position are separate satellites in receivers.
  static bool _sameBand(String a, String b) {
    bool c(String n) => RegExp(r'(^|[^a-z])c([^a-z]|$)|c[-_ ]?band', caseSensitive: false).hasMatch(n);
    return c(a) == c(b);
  }

  /// Same satellite and polarity; the exact frequency first, else within 2 MHz.
  static Transponder? _matchTransponder(ReceiverDatabase target, int satId, Transponder s) {
    Transponder? near;
    for (final t in target.transponders) {
      if (t.satId != satId || t.polarity != s.polarity) continue;
      final d = (t.frequencyMhz - s.frequencyMhz).abs();
      if (d == 0) return t;
      if (d <= 2) near ??= t;
    }
    return near;
  }
}
