import '../codecs/arabic_codecs.dart';
import '../models/receiver_database.dart';
import 'transliterator.dart';

/// One channel in the dictionary: its Latin spellings and Arabic names
/// (any order; the longest name that fits is chosen).
class ArabicNameEntry {
  final List<String> latin;
  final List<String> arabic;

  const ArabicNameEntry({required this.latin, required this.arabic});
}

/// Latin/Arabic channel-name dictionary (assets/data/channel_names_ar.json,
/// refreshed from the internet by AppDataService).
class ChannelNameDictionary {
  final int version;
  final List<ArabicNameEntry> entries;
  final Map<String, ArabicNameEntry> _byLatin = {};
  final Map<String, ArabicNameEntry> _byArabic = {};

  ChannelNameDictionary({required this.version, required this.entries}) {
    for (final e in entries) {
      for (final l in e.latin) {
        _byLatin.putIfAbsent(latinKey(l), () => e);
      }
      for (final a in e.arabic) {
        _byArabic.putIfAbsent(arabicKey(a), () => e);
      }
    }
  }

  factory ChannelNameDictionary.fromJson(Map<String, dynamic> json) {
    final list = (json['channels'] as List? ?? const [])
        .map((raw) {
          final m = raw as Map<String, dynamic>;
          return ArabicNameEntry(
            latin: [for (final s in (m['en'] as List? ?? const [])) s.toString()],
            arabic: [for (final s in (m['ar'] as List? ?? const [])) s.toString()],
          );
        })
        .where((e) => e.latin.isNotEmpty && e.arabic.isNotEmpty)
        .toList();
    return ChannelNameDictionary(
      version: (json['version'] as num?)?.toInt() ?? 0,
      entries: list,
    );
  }

  int get size => entries.length;

  ArabicNameEntry? byLatin(String key) => _byLatin[key];
  ArabicNameEntry? byArabic(String key) => _byArabic[key];

  /// "Al-Jazeera HD" -> "aljazeerahd": lowercase letters, digits and '+' only.
  static String latinKey(String s) {
    final buf = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final isAz = r >= 0x61 && r <= 0x7A;
      final isDigit = r >= 0x30 && r <= 0x39;
      if (isAz || isDigit || r == 0x2B) buf.writeCharCode(r);
    }
    return buf.toString();
  }

  static const _arabicFillerWords = {'قناة', 'قناه', 'تلفزيون', 'تليفزيون'};

  /// Arabic key: no diacritics/tatweel, unified alef/ya/ta marbuta, without
  /// the words "قناة"/"تلفزيون", spaces removed.
  static String arabicKey(String s) {
    final words = s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final kept = words.where((w) => !_arabicFillerWords.contains(w));
    final buf = StringBuffer();
    for (final r in (kept.isEmpty ? words : kept).join().runes) {
      if (r >= 0x064B && r <= 0x0652) continue; // tashkeel
      if (r == 0x0640) continue; // tatweel
      if (r == 0x0623 || r == 0x0625 || r == 0x0622) {
        buf.writeCharCode(0x0627);
      } else if (r == 0x0629) {
        buf.writeCharCode(0x0647);
      } else if (r == 0x0649) {
        buf.writeCharCode(0x064A);
      } else if (r >= 0x0621 && r <= 0x064A) {
        buf.writeCharCode(r);
      } else if (r >= 0x30 && r <= 0x39) {
        buf.writeCharCode(r);
      } else if (r >= 0x41 && r <= 0x5A) {
        buf.writeCharCode(r + 0x20);
      } else if (r >= 0x61 && r <= 0x7A) {
        buf.writeCharCode(r);
      }
    }
    return buf.toString();
  }
}

/// Where an Arabic name came from, best first.
enum ArabizeSource {
  /// A name the user typed for this channel before (learned on this phone).
  learned,

  /// The app's dictionary of real channel names (refreshed from the internet).
  dictionary,

  /// The channel's official Arabic name found online (Wikidata).
  online,

  /// Translated word by word with the meaning ("Nile Sport" -> "النيل الرياضية").
  meaning,

  /// Spelled as it sounds ("Koky" -> "كوكي").
  sound,
}

class ArabizeProposal {
  final Channel channel;
  final String oldName;

  /// Changed when the user edits the name on the review screen.
  String newName;
  final String? satelliteName;
  ArabizeSource source;

  ArabizeProposal({
    required this.channel,
    required this.oldName,
    required this.newName,
    this.satelliteName,
    this.source = ArabizeSource.dictionary,
  });

  /// Not a real channel name: worth a look before applying.
  bool get approximate => source == ArabizeSource.meaning || source == ArabizeSource.sound;
}

class ArabizeReport {
  final List<ArabizeProposal> proposals;

  /// Latin names that could not be arabized.
  final List<Channel> notFound;

  /// Channels already carrying the chosen Arabic name.
  final int unchanged;

  const ArabizeReport({
    required this.proposals,
    required this.notFound,
    required this.unchanged,
  });
}

/// Satellite id used for channels whose satellite is not known.
const int unknownSatelliteId = -1;

class Arabizer {
  final ChannelNameDictionary dictionary;

  const Arabizer(this.dictionary);

  static const _qualityTags = {
    'hd': 'HD',
    'fhd': 'FHD',
    'uhd': 'UHD',
    '4k': '4K',
    '8k': '8K',
    'sd': '',
    'hevc': '',
    'h265': '',
  };

  /// Builds the list of renames without changing anything.
  ///
  /// [satelliteIds] null = every satellite; otherwise only channels on these
  /// satellites ([unknownSatelliteId] selects channels without one).
  /// Order for each name: the dictionary, then [onlineNames] (official
  /// names found online, by [ChannelNameDictionary.latinKey]), then — with
  /// [transliterateUnknown] — a translation by meaning, then by sound.
  ArabizeReport propose({
    required ReceiverDatabase db,
    required int maxLength,
    Set<int>? satelliteIds,
    bool includeRadio = true,
    bool transliterateUnknown = false,
    Map<String, String> onlineNames = const {},
    Map<String, String> learnedNames = const {},
  }) {
    final proposals = <ArabizeProposal>[];
    final notFound = <Channel>[];
    var unchanged = 0;
    final channels = includeRadio ? db.allChannels : db.tvChannels;

    String? learnedFor(String name) {
      if (learnedNames.isEmpty) return null;
      final v = learnedNames[learnedKey(name)];
      return v != null && v.length <= maxLength ? v : null;
    }

    for (final ch in channels) {
      final sat = db.satelliteOfChannel(ch);
      if (satelliteIds != null && !satelliteIds.contains(sat?.id ?? unknownSatelliteId)) {
        continue;
      }
      String? newName;
      var source = ArabizeSource.dictionary;
      final learned = learnedFor(ch.name);
      if (learned != null) {
        newName = learned;
        source = ArabizeSource.learned;
      }
      newName ??= arabicNameFor(ch.name, maxLength);
      if (newName == null && onlineNames.isNotEmpty) {
        newName = onlineNameFor(ch.name, maxLength, onlineNames);
        source = ArabizeSource.online;
      }
      if (newName == null && transliterateUnknown) {
        final t = _approximate(ch.name, maxLength);
        newName = t?.$1;
        source = t?.$2 ?? source;
      }
      if (newName == null) {
        if (!containsArabic(ch.name)) notFound.add(ch);
        continue;
      }
      if (source != ArabizeSource.learned) {
        // The user renamed this Arabic name before: their name wins.
        final mine = learnedFor(newName);
        if (mine != null) {
          newName = mine;
          source = ArabizeSource.learned;
        }
      }
      // Same letters, only tatweel or diacritics differ: keep the user's style.
      if (source != ArabizeSource.learned &&
          newName != ch.name &&
          containsArabic(ch.name) &&
          ChannelNameDictionary.arabicKey(newName) == ChannelNameDictionary.arabicKey(ch.name)) {
        newName = ch.name;
      }
      if (newName == ch.name) {
        unchanged++;
        continue;
      }
      proposals.add(ArabizeProposal(
        channel: ch,
        oldName: ch.name,
        newName: newName,
        satelliteName: sat?.name,
        source: source,
      ));
    }
    return ArabizeReport(
      proposals: proposals,
      notFound: notFound,
      unchanged: unchanged,
    );
  }

  /// The Arabic name auto-arabize gives a channel called [name] from the
  /// user's learned names and the dictionary only (no guessing), or null.
  String? knownArabicName(String name, int maxLength, {Map<String, String> learnedNames = const {}}) {
    String? learned(String n) {
      final v = learnedNames[learnedKey(n)];
      return v != null && v.length <= maxLength ? v : null;
    }

    final found = learned(name) ?? arabicNameFor(name, maxLength);
    return found == null ? null : learned(found) ?? found;
  }

  /// Key of [name] in the learned names: [ChannelNameDictionary.latinKey]
  /// for Latin names, `ar:` + [ChannelNameDictionary.arabicKey] for Arabic
  /// ones (so a dictionary name the user corrected is found again).
  static String learnedKey(String name) =>
      containsArabic(name) ? 'ar:${ChannelNameDictionary.arabicKey(name)}' : ChannelNameDictionary.latinKey(name);

  /// Arabic name for [name] that fits [maxLength] characters, or null when the
  /// dictionary does not know the channel. Already-Arabic names are matched
  /// too, so they can be swapped for a longer/shorter variant.
  String? arabicNameFor(String name, int maxLength) {
    final c = _dictionaryVariants(name);
    return c == null ? null : _pick(c.$1, c.$2, maxLength);
  }

  /// Every name the dictionary could give [name] (each variant with the
  /// quality tag of [name], if any), whatever the length limit.
  List<String> dictionaryNamesFor(String name) {
    final c = _dictionaryVariants(name);
    if (c == null) return const [];
    return {for (final v in c.$1) c.$2.isEmpty ? v : '$v ${c.$2}'}.toList();
  }

  (List<String>, String)? _dictionaryVariants(String name) {
    final parsed = _splitQuality(name);
    final core = parsed.$1;
    final quality = parsed.$2;
    if (core.trim().isEmpty) return null;

    if (containsArabic(core)) {
      final e = dictionary.byArabic(ChannelNameDictionary.arabicKey(core));
      return e == null ? null : (e.arabic, quality);
    }

    final key = ChannelNameDictionary.latinKey(core);
    if (key.isEmpty) return null;
    var entry = dictionary.byLatin(key);
    if (entry == null && key.endsWith('tv') && key.length > 4) {
      entry = dictionary.byLatin(key.substring(0, key.length - 2));
    }
    if (entry != null) return (entry.arabic, quality);

    // "SSC 3", "beIN Sports 2": base name + number.
    final m = RegExp(r'^(.*?[A-Za-z].*?)[\s\-_]*(\d{1,2})$').firstMatch(core.trim());
    if (m != null) {
      final base = dictionary.byLatin(ChannelNameDictionary.latinKey(m.group(1)!));
      final endsInDigit = RegExp(r'\d$');
      if (base != null && !base.arabic.any(endsInDigit.hasMatch)) {
        return ([for (final a in base.arabic) '$a ${m.group(2)}'], quality);
      }
    }
    return null;
  }

  /// Approximate Arabic spelling of a Latin name (quality tag kept when it
  /// fits), or null for Arabic names and names without letters.
  String? approximateNameFor(String name, int maxLength) => _approximate(name, maxLength)?.$1;

  (String, ArabizeSource)? _approximate(String name, int maxLength) {
    final (core, quality) = _splitQuality(name);
    final t = const Transliterator().translate(core);
    if (t == null) return null;
    return (
      _withTag(t.text, quality, maxLength),
      t.meaningful ? ArabizeSource.meaning : ArabizeSource.sound,
    );
  }

  /// Latin names (quality tags removed) that need an online lookup: not in
  /// the dictionary and not Arabic already.
  Iterable<String> namesToLookUp(Iterable<Channel> channels) sync* {
    for (final ch in channels) {
      if (containsArabic(ch.name) || arabicNameFor(ch.name, 64) != null) continue;
      final (core, _) = _splitQuality(ch.name);
      if (RegExp('[A-Za-z]').hasMatch(core)) yield core;
    }
  }

  /// Official name found online for [name], with its quality tag if it fits.
  String? onlineNameFor(String name, int maxLength, Map<String, String> onlineNames) {
    final (core, quality) = _splitQuality(name);
    final ar = onlineNames[ChannelNameDictionary.latinKey(core)];
    return ar == null ? null : _withTag(ar, quality, maxLength);
  }

  static String _withTag(String ar, String quality, int maxLength) {
    final withTag = quality.isEmpty ? ar : '$ar $quality';
    return shortenName(withTag.length <= maxLength ? withTag : ar, maxLength);
  }

  /// Removes HD/FHD/4K/SD... words; returns (name without them, tag to keep).
  (String, String) _splitQuality(String name) {
    final words = name.trim().split(RegExp(r'[\s_]+'));
    var quality = '';
    final kept = <String>[];
    for (final w in words) {
      final tag = _qualityTags[w.toLowerCase()];
      if (tag != null && kept.isNotEmpty) {
        if (quality.isEmpty && tag.isNotEmpty) quality = tag;
      } else {
        kept.add(w);
      }
    }
    return (kept.join(' '), quality);
  }

  /// Longest variant that fits; keeps the quality tag when there is room.
  static String _pick(List<String> variants, String quality, int maxLength) {
    final suffix = quality.isEmpty ? '' : ' $quality';
    String? best;
    for (final v in variants) {
      if (v.length + suffix.length <= maxLength && (best == null || v.length > best.length)) {
        best = v;
      }
    }
    if (best != null) return best + suffix;
    for (final v in variants) {
      if (v.length <= maxLength && (best == null || v.length > best.length)) {
        best = v;
      }
    }
    if (best != null) return best;
    final shortest = variants.reduce((a, b) => a.length <= b.length ? a : b);
    return shortenName(shortest, maxLength);
  }
}

/// Cuts [name] to [maxLength] characters at a word boundary when possible.
String shortenName(String name, int maxLength) {
  final trimmed = name.trim();
  if (trimmed.length <= maxLength) return trimmed;
  final cut = trimmed.substring(0, maxLength);
  final lastSpace = cut.lastIndexOf(' ');
  if (lastSpace >= maxLength ~/ 2) return cut.substring(0, lastSpace).trim();
  return cut.trim();
}
