import '../models/receiver_database.dart';
import '../tools/list_tools.dart';
import 'kingofsat.dart';

/// A channel KingOfSat lists for a position that the file does not have.
class MissingChannel {
  final KosTransponder transponder;
  final KosChannel channel;

  /// The file's transponder for it (same polarity, frequency ±3 MHz), or
  /// null when that transponder has to be added too.
  final Transponder? fileTransponder;

  /// A channel of the file with the same name on another frequency (it has
  /// probably moved).
  final Channel? sameName;

  const MissingChannel(this.transponder, this.channel, this.fileTransponder, this.sameName);
}

class MissingChannelsReport {
  final int added;
  final int newTransponders;

  /// Channels the file has no channel of the same kind to copy from.
  final int skipped;

  const MissingChannelsReport(this.added, this.newTransponders, this.skipped);
}

class MissingChannels {
  MissingChannels._();

  /// Channels of [kos] that no channel of the satellites [satIds] has. A
  /// channel is there when a transponder with the same polarity within
  /// 3 MHz carries its SID, or a channel with its name or video PID (the
  /// SID changed).
  static List<MissingChannel> find(ReceiverDatabase db, Set<int> satIds, List<KosTransponder> kos) {
    final mine = db.transponders.where((t) => satIds.contains(t.satId)).toList();
    final on = <Transponder, List<Channel>>{};
    final byName = <String, Channel>{};
    for (final c in db.allChannels) {
      final tp = db.findTransponder(c.tpId);
      if (tp != null && satIds.contains(tp.satId)) (on[tp] ??= []).add(c);
      byName.putIfAbsent(ListTools.nameKey(c.name), () => c);
    }
    final out = <MissingChannel>[];
    for (final k in kos) {
      final near = mine.where((t) => t.polarity == k.polarity && (t.frequencyMhz - k.frequency).abs() <= 3).toList()
        ..sort((a, b) => (a.frequencyMhz - k.frequency).abs().compareTo((b.frequencyMhz - k.frequency).abs()));
      final here = [for (final t in near) ...?on[t]];
      final sids = {for (final c in here) c.sid};
      final names = {for (final c in here) ListTools.nameKey(c.name)};
      final vpids = {
        for (final c in here)
          if (!c.isRadio && c.vpid > 0 && c.vpid < 0x1FFF) c.vpid
      };
      for (final c in k.channels) {
        if (c.audio.isEmpty && (c.radio || c.vpid == null)) continue; // data service
        if (sids.contains(c.sid) || names.contains(ListTools.nameKey(c.name))) continue;
        if (!c.radio && c.vpid != null && vpids.contains(c.vpid)) continue;
        out.add(MissingChannel(k, c, near.firstOrNull, byName[ListTools.nameKey(c.name)]));
      }
    }
    return out;
  }

  /// Satellites of [db] that [kos] describes although their position is
  /// not known (a name like "سمير" or "Sat 1"): at least 40 % of their
  /// transponders (and 5 or more) are on KingOfSat's list.
  static List<Satellite> recognise(ReceiverDatabase db, List<Satellite> candidates, List<KosTransponder> kos) {
    final out = <Satellite>[];
    for (final s in candidates) {
      final tps = db.transponders.where((t) => t.satId == s.id).toList();
      final hits = tps
          .where((t) => kos.any((k) => k.polarity == t.polarity && (k.frequency - t.frequencyMhz).abs() <= 3))
          .length;
      if (hits >= 5 && hits >= tps.length * 0.4) out.add(s);
    }
    return out;
  }

  /// KingOfSat names with accents folded ("Algérie" -> "Algerie"): the
  /// receivers' Latin tables do not all have them.
  static String plainName(String name) {
    const from = 'àáâãäåèéêëìíîïòóôõöùúûüýÿçñÀÁÂÃÄÅÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÝÇÑ';
    const to = 'aaaaaaeeeeiiiiooooouuuuyycnAAAAAAEEEEIIIIOOOOOUUUUYCN';
    final b = StringBuffer();
    for (final r in name.runes) {
      final ch = String.fromCharCode(r);
      final i = from.indexOf(ch);
      if (i >= 0) {
        b.write(to[i]);
      } else if (ch == 'ß') {
        b.write('ss');
      } else if (r >= 0x2010 && r <= 0x2015) {
        b.write('-');
      } else if (r == 0x2018 || r == 0x2019) {
        b.write("'");
      } else if (r < 0x2000) {
        b.write(ch);
      }
    }
    return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Satellite of [group] that a KingOfSat transponder belongs to: the one
  /// with the same name, else the one with the most transponders.
  static int satelliteFor(ReceiverDatabase db, List<Satellite> group, String kosSatellite) {
    String key(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final k = key(kosSatellite);
    for (final s in group) {
      if (key(s.name) == k) return s.id;
    }
    for (final s in group) {
      final n = key(s.name);
      if (n.length >= 4 && k.length >= 4 && (n.startsWith(k) || k.startsWith(n))) return s.id;
    }
    final count = <int, int>{};
    for (final t in db.transponders) {
      count[t.satId] = (count[t.satId] ?? 0) + 1;
    }
    final sorted = [...group]..sort((a, b) => (count[b.id] ?? 0) - (count[a.id] ?? 0));
    return sorted.isEmpty ? -1 : sorted.first.id;
  }

  /// Adds [items] at the end of the TV and radio lists, with the missing
  /// transponders on the matching satellite of [group]. [nameFor] gives
  /// the name to write (default: KingOfSat's, cut to [maxNameChars]).
  static MissingChannelsReport add(
    ChannelCreatingFormat plugin,
    ReceiverDatabase db,
    List<MissingChannel> items,
    List<Satellite> group, {
    required int maxNameChars,
    String Function(KosChannel)? nameFor,
  }) {
    final created = <String, Transponder>{};
    var added = 0, newTps = 0, skipped = 0;
    for (final m in items) {
      final k = m.transponder;
      var tp = m.fileTransponder ?? created['${k.frequencyMhz}${k.polarityLabel}'];
      if (tp == null) {
        final satId = satelliteFor(db, group, k.satellite);
        tp = plugin.addTransponder(db, satId, k.frequencyMhz, k.symbolRate, k.polarity);
        created['${k.frequencyMhz}${k.polarityLabel}'] = tp;
        newTps++;
      }
      var name = nameFor?.call(m.channel) ?? plainName(m.channel.name);
      if (name.length > maxNameChars) name = name.substring(0, maxNameChars).trimRight();
      final ch = plugin.createChannel(db, m.channel.toSpec(k, name: name), tp);
      if (ch == null) {
        skipped++;
        continue;
      }
      (ch.isRadio ? db.radioChannels : db.tvChannels).add(ch);
      added++;
    }
    return MissingChannelsReport(added, newTps, skipped);
  }

  /// For formats that cannot take new channels: only the transponders
  /// (the receiver then finds the channels with a scan). Returns how many.
  static int addTransponders(
    TransponderAddingFormat plugin,
    ReceiverDatabase db,
    List<MissingChannel> items,
    List<Satellite> group,
  ) {
    final done = <String>{};
    for (final m in items) {
      final k = m.transponder;
      if (m.fileTransponder != null || !done.add('${k.frequencyMhz}${k.polarityLabel}')) continue;
      plugin.addTransponder(db, satelliteFor(db, group, k.satellite), k.frequencyMhz, k.symbolRate, k.polarity);
    }
    return done.length;
  }
}
