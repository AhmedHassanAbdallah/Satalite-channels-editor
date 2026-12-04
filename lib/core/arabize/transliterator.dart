/// Approximate Arabic spelling of Latin channel names that are not in the
/// dictionary ("Nahar Drama" -> "نهار دراما", "CBC" -> "سي بي سي").
/// Output only uses letters that Windows-1256 and ISO-8859-6 can store.
class Transliterator {
  const Transliterator();

  /// Common words in channel names.
  static const Map<String, String> words = {
    'tv': 'تي في',
    'channel': 'تشانل',
    'sport': 'سبورت',
    'sports': 'سبورتس',
    'news': 'نيوز',
    'drama': 'دراما',
    'cinema': 'سينما',
    'cima': 'سيما',
    'movie': 'موفي',
    'movies': 'موفيز',
    'film': 'فيلم',
    'films': 'أفلام',
    'aflam': 'أفلام',
    'music': 'ميوزك',
    'kids': 'كيدز',
    'kid': 'كيد',
    'baby': 'بيبي',
    'junior': 'جونيور',
    'cartoon': 'كرتون',
    'toon': 'تون',
    'toons': 'تونز',
    'quran': 'القرآن',
    'koran': 'القرآن',
    'plus': 'بلس',
    'max': 'ماكس',
    'life': 'لايف',
    'live': 'لايف',
    'family': 'فاميلي',
    'comedy': 'كوميدي',
    'action': 'أكشن',
    'series': 'سيريز',
    'classic': 'كلاسيك',
    'masr': 'مصر',
    'misr': 'مصر',
    'egypt': 'مصر',
    'cairo': 'القاهرة',
    'radio': 'راديو',
    'fm': 'إف إم',
    'hayah': 'حياة',
    'hayat': 'حياة',
    'nahar': 'نهار',
    'one': 'وان',
    'two': 'تو',
    'on': 'أون',
    'world': 'ورلد',
    'gold': 'جولد',
    'star': 'ستار',
    'stars': 'ستارز',
    'top': 'توب',
    'home': 'هوم',
    'food': 'فود',
    'cooking': 'كوكينج',
    'travel': 'ترافل',
    'show': 'شو',
    'time': 'تايم',
    'arab': 'عرب',
    'arabic': 'عربي',
    'islam': 'إسلام',
    'islamic': 'إسلامي',
    'sunnah': 'السنة',
    'media': 'ميديا',
    'shopping': 'شوبينج',
    'shop': 'شوب',
    'tube': 'تيوب',
    'net': 'نت',
    'zone': 'زون',
    'box': 'بوكس',
    'nile': 'نايل',
    'sat': 'سات',
    'mix': 'ميكس',
    'hits': 'هيتس',
    'hit': 'هيت',
    'love': 'لاف',
    'zaman': 'زمان',
    'beauty': 'بيوتي',
    'fashion': 'فاشون',
    'health': 'هيلث',
    'mosalsalat': 'مسلسلات',
    'aghani': 'أغاني',
    'tarab': 'طرب',
    'nour': 'نور',
    'noor': 'نور',
    'rahma': 'رحمة',
    'iqraa': 'اقرأ',
    'iqra': 'اقرأ',
    'balad': 'بلد',
    'watan': 'وطن',
    'sada': 'صدى',
    'lady': 'ليدي',
    'today': 'توداي',
    'first': 'فيرست',
    'new': 'نيو',
    'hd': 'إتش دي',
    'kareem': 'كريم',
    'karim': 'كريم',
    'quraan': 'القرآن',
    'bein': 'بي إن',
    'sky': 'سكاي',
    'arabia': 'عربية',
    'arabiya': 'العربية',
    'khalijia': 'خليجية',
    'khaleejia': 'خليجية',
    'aan': 'الآن',
    'tamer': 'تامر',
  };

  static const Map<String, String> letterNames = {
    'a': 'إيه',
    'b': 'بي',
    'c': 'سي',
    'd': 'دي',
    'e': 'إي',
    'f': 'إف',
    'g': 'جي',
    'h': 'إتش',
    'i': 'آي',
    'j': 'جيه',
    'k': 'كيه',
    'l': 'إل',
    'm': 'إم',
    'n': 'إن',
    'o': 'أو',
    'p': 'بي',
    'q': 'كيو',
    'r': 'آر',
    's': 'إس',
    't': 'تي',
    'u': 'يو',
    'v': 'في',
    'w': 'دبليو',
    'x': 'إكس',
    'y': 'واي',
    'z': 'زد',
  };

  static const Map<String, String> _consonants = {
    'b': 'ب',
    'd': 'د',
    'f': 'ف',
    'g': 'ج',
    'h': 'ه',
    'j': 'ج',
    'k': 'ك',
    'l': 'ل',
    'm': 'م',
    'n': 'ن',
    'p': 'ب',
    'q': 'ق',
    'r': 'ر',
    's': 'س',
    't': 'ت',
    'v': 'ف',
    'w': 'و',
    'x': 'كس',
    'z': 'ز',
  };

  static const List<(String, String)> _consonantPairs = [
    ('tion', 'شن'),
    ('sh', 'ش'),
    ('ch', 'تش'),
    ('kh', 'خ'),
    ('th', 'ث'),
    ('gh', 'غ'),
    ('ph', 'ف'),
    ('ck', 'ك'),
    ('qu', 'كو'),
  ];

  /// (letters, at word start, elsewhere)
  static const List<(String, String, String)> _vowelPairs = [
    ('oo', 'أو', 'و'),
    ('ou', 'أو', 'و'),
    ('oa', 'أو', 'و'),
    ('au', 'أو', 'و'),
    ('ee', 'إي', 'ي'),
    ('ea', 'إي', 'ي'),
    ('ie', 'إي', 'ي'),
    ('ai', 'أي', 'اي'),
    ('ay', 'أي', 'اي'),
    ('ei', 'إي', 'اي'),
    ('ey', 'إي', 'اي'),
    ('aa', 'آ', 'ا'),
  ];

  static const String _vowels = 'aeiou';

  /// Arabic spelling of [name], or null when it has no Latin letters or is
  /// already Arabic.
  String? transliterate(String name) {
    if (RegExp(r'[؀-ۿ]').hasMatch(name)) return null;
    if (!RegExp(r'[A-Za-z]').hasMatch(name)) return null;
    final allCaps = name == name.toUpperCase();

    // Words and letter/digit runs: "MBC2+" -> MBC, 2, +
    final tokens = RegExp(r'[A-Za-z]+|\d+|\+').allMatches(name).map((m) => m.group(0)!).toList();
    final out = <String>[];
    var joinNext = false;
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      String ar;
      final lower = t.toLowerCase();
      if (t == '+') {
        ar = 'بلس';
      } else if (RegExp(r'^\d+$').hasMatch(t)) {
        ar = t;
      } else if ((lower == 'al' || lower == 'el') &&
          i + 1 < tokens.length &&
          RegExp(r'^[A-Za-z]').hasMatch(tokens[i + 1])) {
        joinNext = true;
        continue;
      } else if (words.containsKey(lower)) {
        ar = words[lower]!;
      } else if (_isAcronym(t, allCaps)) {
        ar = lower.split('').map((c) => letterNames[c]!).join(' ');
      } else {
        ar = _phonetic(lower);
        if (ar.isEmpty) ar = lower.split('').map((c) => letterNames[c]!).join(' ');
      }
      if (joinNext) {
        // "Al Nahar" -> "النهار"; an existing "ال" is not doubled.
        out.add(ar.startsWith('ال') ? ar : 'ال$ar');
        joinNext = false;
      } else {
        out.add(ar);
      }
    }
    final result = out.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return result.isEmpty ? null : result;
  }

  bool _isAcronym(String t, bool nameAllCaps) {
    final lower = t.toLowerCase();
    if (lower.length == 1) return true;
    final hasVowel = lower.split('').any((c) => _vowels.contains(c) || c == 'y');
    if (!hasVowel && lower.length <= 5) return true;
    // "ART Aflam": a short all-caps word in a mixed-case name.
    return !nameAllCaps && t.length <= 3 && t == t.toUpperCase();
  }

  String _phonetic(String word) {
    // "Elsharq" -> "ال" + "sharq".
    if (word.length >= 6 && (word.startsWith('el') || word.startsWith('al')) && !_vowels.contains(word[2])) {
      final rest = words[word.substring(2)] ?? _phonetic(word.substring(2));
      return rest.startsWith('ال') ? rest : 'ال$rest';
    }
    // Collapse doubled consonants ("rotanna" -> "rotana"); "ee"/"oo" stay.
    final w = StringBuffer();
    for (var i = 0; i < word.length; i++) {
      if (i > 0 && word[i] == word[i - 1] && !_vowels.contains(word[i])) continue;
      w.write(word[i]);
    }
    final s = w.toString();
    final out = StringBuffer();
    var i = 0;
    outer:
    while (i < s.length) {
      final first = i == 0;
      for (final (k, v) in _consonantPairs) {
        if (s.startsWith(k, i)) {
          out.write(v);
          i += k.length;
          continue outer;
        }
      }
      for (final (k, start, mid) in _vowelPairs) {
        if (s.startsWith(k, i)) {
          out.write(first ? start : mid);
          i += k.length;
          continue outer;
        }
      }
      final c = s[i];
      final last = i == s.length - 1;
      switch (c) {
        case 'a':
          out.write(first ? 'أ' : 'ا');
        case 'e':
          if (first) {
            out.write('إ');
          } else if (last && s.length <= 2) {
            out.write('ي');
          }
        case 'i':
          out.write(first ? 'إي' : 'ي');
        case 'o':
        case 'u':
          out.write(first ? 'أو' : 'و');
        case 'y':
          out.write('ي');
        case 'c':
          final next = i + 1 < s.length ? s[i + 1] : '';
          out.write('eiy'.contains(next) && next.isNotEmpty ? 'س' : 'ك');
        default:
          out.write(_consonants[c] ?? '');
      }
      i++;
    }
    return out.toString();
  }
}
