import '../models/receiver_database.dart';

/// Whole-list actions that need no extra input: duplicates, encrypted
/// channels, alphabetical order and favourites.
class ListTools {
  ListTools._();

  static final RegExp _marks = RegExp('[ـًٌٍَُِّْٰ]');
  static final RegExp _arabic = RegExp('[؀-ۿ]');

  /// Name as compared: no tatweel, diacritics, spaces or case; alef and
  /// teh marbuta forms joined.
  static String nameKey(String name) => name
      .replaceAll(_marks, '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .toLowerCase()
      .replaceAll(RegExp(r'[\s._\-|]+'), '');

  /// Key of the service a channel carries: satellite + frequency +
  /// polarity + SID; channels without a known transponder or SID use the
  /// name instead.
  static String serviceKey(ReceiverDatabase db, Channel ch) {
    final tp = db.findTransponder(ch.tpId);
    final where = tp == null ? '?' : '${tp.satId}|${tp.frequencyMhz}|${tp.polarityLabel}';
    if (tp != null && ch.sid > 0) return '${ch.isRadio ? 'R' : 'T'}|$where|${ch.sid}';
    return '${ch.isRadio ? 'R' : 'T'}|$where|n|${nameKey(ch.name)}';
  }

  /// Later copies of a channel already in the list (the first one stays).
  static List<Channel> duplicates(ReceiverDatabase db, Iterable<Channel> channels) {
    final seen = <String>{};
    return [
      for (final c in channels)
        if (!seen.add(serviceKey(db, c))) c,
    ];
  }

  /// Channels the file marks as encrypted.
  static List<Channel> scrambled(Iterable<Channel> channels) => [
        for (final c in channels)
          if (c.scrambled == true) c,
      ];

  /// Whether the file records which channels are encrypted.
  static bool knowsScrambled(ReceiverDatabase db) => db.allChannels.any((c) => c.scrambled != null);

  /// Sorts by name: Arabic names first (أ → ي), then Latin (A → Z), then
  /// names without letters. Numbers count by value ("SSC 2" before "SSC 10").
  /// Stable; returns how many channels moved.
  static int sortByName(List<Channel> list) {
    final before = [...list];
    final keys = {for (final c in list) c: _sortKey(c.name)};
    final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
    indexed.sort((a, b) {
      final ka = keys[a.$2]!, kb = keys[b.$2]!;
      final r = ka.$1.compareTo(kb.$1);
      if (r != 0) return r;
      final n = _compareNatural(ka.$2, kb.$2);
      return n != 0 ? n : a.$1.compareTo(b.$1);
    });
    for (var i = 0; i < list.length; i++) {
      list[i] = indexed[i].$2;
    }
    var moved = 0;
    for (var i = 0; i < list.length; i++) {
      if (!identical(list[i], before[i])) moved++;
    }
    return moved;
  }

  static (int, String) _sortKey(String name) {
    final k = name.replaceAll(_marks, '').replaceAll(RegExp('[أإآٱ]'), 'ا').toLowerCase().trim();
    final first = RegExp(r'[\p{L}]', unicode: true).firstMatch(k);
    if (first == null) return (2, k);
    return (_arabic.hasMatch(first.group(0)!) ? 0 : 1, k.substring(first.start));
  }

  static int _compareNatural(String a, String b) {
    final re = RegExp(r'\d+|\D+');
    final pa = re.allMatches(a).map((m) => m.group(0)!).toList();
    final pb = re.allMatches(b).map((m) => m.group(0)!).toList();
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final na = int.tryParse(pa[i]), nb = int.tryParse(pb[i]);
      final r = na != null && nb != null ? na.compareTo(nb) : pa[i].compareTo(pb[i]);
      if (r != 0) return r;
    }
    return pa.length.compareTo(pb.length);
  }

  /// Takes every channel out of all favourite groups; returns how many
  /// channels changed.
  static int clearFavorites(Iterable<Channel> channels) {
    var n = 0;
    for (final c in channels) {
      if (c.favoriteMask != null && c.favoriteMask != 0) {
        c.favoriteMask = 0;
        n++;
      }
    }
    return n;
  }
}
