/// Arabic name for a Latin channel name that is not in the dictionary.
///
/// Words with a meaning are translated ("Nile Sport" -> "النيل الرياضية",
/// "Al Nahar Drama" -> "النهار دراما", "Watania 2" -> "الوطنية 2"); other words
/// are spelled as they sound ("CBC" -> "سي بي سي", "Koky" -> "كوكي").
/// Output only uses letters that Windows-1256 and ISO-8859-6 can store.
class Transliteration {
  final String text;

  /// At least one word was translated by meaning (not only by sound).
  final bool meaningful;

  const Transliteration(this.text, {required this.meaningful});
}

class Transliterator {
  const Transliterator();

  /// English words translated by meaning.
  static const Map<String, String> meaningWords = {
    'news': 'الإخبارية',
    'sport': 'الرياضية',
    'sports': 'الرياضية',
    'kids': 'للأطفال',
    'kid': 'للأطفال',
    'children': 'للأطفال',
    'cinema': 'سينما',
    'movie': 'أفلام',
    'movies': 'أفلام',
    'film': 'أفلام',
    'films': 'أفلام',
    'drama': 'دراما',
    'series': 'مسلسلات',
    'music': 'موسيقى',
    'songs': 'أغاني',
    'comedy': 'كوميدي',
    'family': 'العائلة',
    'food': 'الطبخ',
    'cooking': 'الطبخ',
    'kitchen': 'المطبخ',
    'documentary': 'الوثائقية',
    'docu': 'الوثائقية',
    'quran': 'القرآن الكريم',
    'koran': 'القرآن الكريم',
    'quraan': 'القرآن الكريم',
    'islamic': 'الإسلامية',
    'islam': 'الإسلام',
    'life': 'الحياة',
    'live': 'مباشر',
    'world': 'العالم',
    'arab': 'العربية',
    'arabic': 'العربية',
    'arabia': 'العربية',
    'egypt': 'مصر',
    'egyptian': 'المصرية',
    'international': 'الدولية',
    'business': 'الاقتصادية',
    'economy': 'الاقتصادية',
    'weather': 'الطقس',
    'health': 'الصحة',
    'education': 'التعليمية',
    'educational': 'التعليمية',
    'culture': 'الثقافية',
    'nature': 'الطبيعة',
    'travel': 'السياحة',
    'tourism': 'السياحة',
    'shopping': 'التسوق',
    'shop': 'التسوق',
    'fashion': 'الموضة',
    'beauty': 'الجمال',
    'women': 'المرأة',
    'woman': 'المرأة',
    'youth': 'الشباب',
    'channel': 'قناة',
    'radio': 'راديو',
    'home': 'البيت',
    'cartoon': 'كرتون',
    'cartoons': 'كرتون',
    'classic': 'كلاسيك',
    'history': 'التاريخ',
    'science': 'العلوم',
    'animals': 'الحيوانات',
    'prophet': 'النبي',
  };

  /// Arabic words written in Latin letters, back to Arabic.
  static const Map<String, String> arabicWords = {
    // From the Sat Dish word list.
    'fath': 'الفتح',
    'fatih': 'الفتح',
    'fatah': 'الفتح',
    'rahmah': 'الرحمة',
    'rahman': 'الرحمن',
    'risala': 'الرسالة',
    'risalah': 'الرسالة',
    'sharja': 'الشارقة',
    'sharqa': 'الشارقة',
    'azhar': 'الأزهر',
    'azhari': 'الأزهري',
    'sonna': 'السنة',
    'sonnah': 'السنة',
    'hikma': 'الحكمة',
    'hikmah': 'الحكمة',
    'nur': 'نور',
    'salam': 'السلام',
    'salaam': 'السلام',
    'amal': 'أمل',
    'wafa': 'وفاء',
    'wafaa': 'وفاء',
    'qahera': 'القاهرة',
    'kahera': 'القاهرة',
    'cairo': 'القاهرة',
    'nas': 'الناس',
    'hayah': 'الحياة',
    'hayat': 'الحياة',
    'nahar': 'النهار',
    'mehwar': 'المحور',
    'tahrir': 'التحرير',
    'balad': 'البلد',
    'sharq': 'الشرق',
    'watan': 'وطن',
    'aan': 'الآن',
    'youm': 'اليوم',
    'masriya': 'المصرية',
    'masria': 'المصرية',
    'masrya': 'المصرية',
    'masr': 'مصر',
    'misr': 'مصر',
    'oula': 'الأولى',
    'aoula': 'الأولى',
    'thania': 'الثانية',
    'rahma': 'الرحمة',
    'majd': 'المجد',
    'fajr': 'الفجر',
    'maaref': 'المعارف',
    'resala': 'الرسالة',
    'resalah': 'الرسالة',
    'iqraa': 'اقرأ',
    'iqra': 'اقرأ',
    'hekma': 'الحكمة',
    'safa': 'صفا',
    'wesal': 'وصال',
    'khalijia': 'الخليجية',
    'khaleejia': 'الخليجية',
    'khaleejiya': 'الخليجية',
    'nour': 'النور',
    'noor': 'النور',
    'sada': 'صدى',
    'zaman': 'زمان',
    'tarab': 'طرب',
    'hekayat': 'حكايات',
    'sahra': 'سهرة',
    'kareem': 'الكريم',
    'karim': 'الكريم',
    'aflam': 'أفلام',
    'mosalsalat': 'مسلسلات',
    'aghani': 'أغاني',
    'watania': 'الوطنية',
    'wataniya': 'الوطنية',
    'ekhbaria': 'الإخبارية',
    'ikhbaria': 'الإخبارية',
    'ekhbariya': 'الإخبارية',
    'riyadia': 'الرياضية',
    'riyadiya': 'الرياضية',
    'thaqafia': 'الثقافية',
    'saudi': 'السعودية',
    'saudia': 'السعودية',
    'ksa': 'السعودية',
    'dubai': 'دبي',
    'sharjah': 'الشارقة',
    'abudhabi': 'أبوظبي',
    'oman': 'عمان',
    'kuwait': 'الكويت',
    'qatar': 'قطر',
    'bahrain': 'البحرين',
    'jordan': 'الأردن',
    'roya': 'رؤيا',
    'iraq': 'العراق',
    'iraqia': 'العراقية',
    'iraqiya': 'العراقية',
    'sudan': 'السودان',
    'sudania': 'السودانية',
    'libya': 'ليبيا',
    'yemen': 'اليمن',
    'syria': 'سوريا',
    'souria': 'سوريا',
    'lebanon': 'لبنان',
    'maroc': 'المغرب',
    'morocco': 'المغرب',
    'algerie': 'الجزائر',
    'algeria': 'الجزائر',
    'tunisia': 'تونس',
    'tunisie': 'تونس',
    'palestine': 'فلسطين',
    'gaza': 'غزة',
    'quds': 'القدس',
    'nile': 'النيل',
    'alexandria': 'الإسكندرية',
    'sahara': 'الصحراء',
    'bahr': 'البحر',
    'mekameleen': 'مكملين',
    'sunnah': 'السنة',
    'sunna': 'السنة',
    'tafsir': 'التفسير',
    'hadith': 'الحديث',
    'dawah': 'الدعوة',
    'nada': 'الندى',
    'insan': 'الإنسان',
    'ahly': 'الأهلي',
    'zamalek': 'الزمالك',
  };

  /// Words with a usual Arabic spelling but no translation (brands, English).
  static const Map<String, String> soundWords = {
    'tv': 'تي في',
    'plus': 'بلس',
    'max': 'ماكس',
    'one': 'وان',
    'two': 'تو',
    'on': 'أون',
    'star': 'ستار',
    'stars': 'ستارز',
    'top': 'توب',
    'gold': 'جولد',
    'time': 'تايم',
    'show': 'شو',
    'media': 'ميديا',
    'tube': 'تيوب',
    'net': 'نت',
    'zone': 'زون',
    'box': 'بوكس',
    'sat': 'سات',
    'mix': 'ميكس',
    'hits': 'هيتس',
    'hit': 'هيت',
    'love': 'لاف',
    'lady': 'ليدي',
    'today': 'توداي',
    'first': 'فيرست',
    'new': 'نيو',
    'hd': 'إتش دي',
    'sky': 'سكاي',
    'bein': 'بي إن',
    'toon': 'تون',
    'toons': 'تونز',
    'baby': 'بيبي',
    'junior': 'جونيور',
    'cima': 'سيما',
    'fm': 'إف إم',
    'tamer': 'تامر',
  };

  /// Every known word (used by tests and the dictionary of the UI).
  static String? knownWord(String lower) => meaningWords[lower] ?? arabicWords[lower] ?? soundWords[lower];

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

  /// Arabic name for [name], or null when it has no Latin letters or is
  /// already Arabic.
  Transliteration? translate(String name) {
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(name)) return null;
    if (!RegExp(r'[A-Za-z]').hasMatch(name)) return null;
    final allCaps = name == name.toUpperCase();

    // Words and letter/digit runs: "MBC2+" -> MBC, 2, +
    final tokens = RegExp(r'[A-Za-z]+|\d+|\+').allMatches(name).map((m) => m.group(0)!).toList();
    final out = <String>[];
    var meaningful = false;
    var joinNext = false;
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      final lower = t.toLowerCase();
      if ((lower == 'al' || lower == 'el') && i + 1 < tokens.length && RegExp(r'^[A-Za-z]').hasMatch(tokens[i + 1])) {
        joinNext = true;
        continue;
      }
      final (ar, meant) = _word(t, allCaps);
      meaningful |= meant;
      if (joinNext) {
        // "Al Nahar" -> "النهار"; an existing "ال" is not doubled.
        out.add(ar.startsWith('ال') ? ar : 'ال$ar');
        joinNext = false;
      } else {
        out.add(ar);
      }
    }
    final result = out.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return result.isEmpty ? null : Transliteration(result, meaningful: meaningful);
  }

  /// Text of [translate], for callers that do not need the level.
  String? transliterate(String name) => translate(name)?.text;

  /// One token: (Arabic, translated by meaning).
  (String, bool) _word(String t, bool nameAllCaps) {
    if (t == '+') return ('بلس', false);
    if (RegExp(r'^\d+$').hasMatch(t)) return (t, false);
    final lower = t.toLowerCase();
    final meant = meaningWords[lower] ?? arabicWords[lower];
    if (meant != null) return (meant, true);
    final sound = soundWords[lower];
    if (sound != null) return (sound, false);
    // "Elsharq" / "Alhayah" -> "ال" + word.
    if (lower.length >= 5 && (lower.startsWith('el') || lower.startsWith('al')) && !_vowels.contains(lower[2])) {
      final rest = lower.substring(2);
      final known = meaningWords[rest] ?? arabicWords[rest];
      if (known != null) return (known.startsWith('ال') ? known : 'ال$known', true);
    }
    // "RoyaTV", "NileSport": camel case words.
    final parts = RegExp(r'[A-Z]?[a-z]+|[A-Z]+(?![a-z])').allMatches(t).map((m) => m.group(0)!).toList();
    if (parts.length > 1) {
      final words = [for (final p in parts) _word(p, nameAllCaps)];
      return (words.map((w) => w.$1).join(' '), words.any((w) => w.$2));
    }
    if (_isAcronym(t, nameAllCaps)) return (lower.split('').map((c) => letterNames[c]!).join(' '), false);
    final ar = _phonetic(lower);
    return (ar.isEmpty ? lower.split('').map((c) => letterNames[c]!).join(' ') : ar, false);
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
      final rest = knownWord(word.substring(2)) ?? _phonetic(word.substring(2));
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
