import '../arabize/arabizer.dart';
import '../models/receiver_database.dart';

/// Result of following another file's order.
class MatchReport {
  final int matched;
  final int renamed;
  final int unmatched;
  const MatchReport(this.matched, this.renamed, this.unmatched);
}

/// Orders a file's channels like another file (any format), e.g. to move a
/// list arranged on one receiver to a different receiver.
///
/// A channel matches by service id on the same frequency (±3 MHz) and
/// polarity, then by service id + name, then by name alone (Latin and Arabic
/// spellings of one channel count as the same name through the dictionary).
/// Channels without a partner keep their order after the matched ones.
class ListMatcher {
  final ChannelNameDictionary? dictionary;

  ListMatcher({this.dictionary});

  String _nameKey(String name) {
    final clean = name.replaceAll('ـ', '');
    final latin = ChannelNameDictionary.latinKey(clean);
    final dict = dictionary;
    if (dict != null) {
      final e = latin.length >= 2 ? dict.byLatin(latin) : dict.byArabic(ChannelNameDictionary.arabicKey(clean));
      if (e != null) return 'd:${dict.entries.indexOf(e)}';
    }
    if (latin.length >= 2) return 'l:$latin';
    return 'a:${ChannelNameDictionary.arabicKey(clean)}';
  }

  /// Reorders [target] like [reference] (TV with TV, radio with radio); with
  /// [copyNames], matched channels also take the reference name (cut to
  /// [maxNameChars]).
  MatchReport apply(
    ReceiverDatabase target,
    ReceiverDatabase reference, {
    bool copyNames = false,
    int maxNameChars = 40,
  }) {
    var matched = 0, renamed = 0, unmatched = 0;
    for (final radio in [false, true]) {
      final list = radio ? target.radioChannels : target.tvChannels;
      final ref = radio ? reference.radioChannels : reference.tvChannels;
      final pool = [...list];
      final bySidFreq = <String, List<Channel>>{};
      final bySidName = <String, List<Channel>>{};
      final byName = <String, List<Channel>>{};
      String? sidFreq(ReceiverDatabase db, Channel c, int delta) {
        final tp = db.findTransponder(c.tpId);
        if (tp == null || c.sid == 0) return null;
        return '${c.sid}/${tp.frequencyMhz + delta}/${tp.polarity.index}';
      }

      for (final c in pool) {
        final k = sidFreq(target, c, 0);
        if (k != null) bySidFreq.putIfAbsent(k, () => []).add(c);
        final n = _nameKey(c.name);
        if (c.sid != 0) bySidName.putIfAbsent('${c.sid}/$n', () => []).add(c);
        byName.putIfAbsent(n, () => []).add(c);
      }
      final used = <Channel>{};
      Channel? take(List<Channel>? options) {
        if (options == null) return null;
        for (final c in options) {
          if (used.add(c)) return c;
        }
        return null;
      }

      final ordered = <Channel>[];
      for (final r in ref) {
        Channel? hit;
        for (var d = 0; hit == null && d <= 3; d++) {
          for (final s in d == 0 ? [0] : [d, -d]) {
            final k = sidFreq(reference, r, s);
            hit ??= k == null ? null : take(bySidFreq[k]);
          }
        }
        final n = _nameKey(r.name);
        hit ??= r.sid != 0 ? take(bySidName['${r.sid}/$n']) : null;
        hit ??= take(byName[n]);
        if (hit == null) continue;
        ordered.add(hit);
        matched++;
        if (copyNames && r.name.trim().isNotEmpty && hit.name != r.name) {
          final name = r.name.length > maxNameChars ? r.name.substring(0, maxNameChars).trimRight() : r.name;
          if (name != hit.name) {
            hit.name = name;
            renamed++;
          }
        }
      }
      final rest = pool.where((c) => !used.contains(c)).toList();
      unmatched += rest.length;
      list
        ..clear()
        ..addAll(ordered)
        ..addAll(rest);
    }
    return MatchReport(matched, renamed, unmatched);
  }
}
