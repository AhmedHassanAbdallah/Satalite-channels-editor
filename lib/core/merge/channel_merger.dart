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

  /// Same key as [ListTools.serviceKey] for a channel on (satellite,
  /// frequency, polarity) of the target list.
  static String _key(Channel ch, (int, int, String)? where) {
    final w = where == null ? '?' : '${where.$1}|${where.$2}|${where.$3}';
    if (where != null && ch.sid > 0) return '${ch.isRadio ? 'R' : 'T'}|$w|${ch.sid}';
    return '${ch.isRadio ? 'R' : 'T'}|$w|n|${ListTools.nameKey(ch.name)}';
  }

  /// The target satellite with the same name, or else at the same orbital
  /// position and band (Nilesat and Eutelsat share 7°W, so names come first).
  static Satellite? _matchSatellite(ReceiverDatabase target, Satellite s) {
    final key = _satKey(s.name);
    if (key.isNotEmpty) {
      for (final t in target.satellites) {
        if (_satKey(t.name) == key) return t;
      }
    }
    final pos = s.orbitalPosition;
    if (pos != null) {
      for (final t in target.satellites) {
        final tp = t.orbitalPosition;
        if (tp != null && (tp - pos).abs() < 0.2 && _sameBand(t.name, s.name)) return t;
      }
    }
    return null;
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
