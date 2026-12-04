import '../models/receiver_database.dart';

/// A kind of channel, recognised by words in its name.
class ChannelCategory {
  final String id;
  final String label;

  /// Favourite-group bit used by Sunplus receivers for this kind (their
  /// built-in group names: 1 news, 2 science, 4 sports, 8 movies, 16 kids,
  /// 32 music, 64 fashion, 128 finance); 0 = no matching group.
  final int favoriteBit;
  final List<String> words;

  const ChannelCategory(this.id, this.label, this.favoriteBit, this.words);

  bool matches(String lowerName) => words.any(lowerName.contains);
}

class ChannelCategories {
  static const List<ChannelCategory> all = [
    ChannelCategory('quran', 'قرآن ودينية', 0, [
      'quran',
      'koran',
      'qoran',
      'قران',
      'قرآن',
      'sunnah',
      'سنة',
      'السنه',
      'makkah',
      'mecca',
      'مكة',
      'madinah',
      'madina',
      'المدينة',
      'iqraa',
      'اقرأ',
      'اقرا',
      'resalah',
      'الرسالة',
      'majd',
      'المجد',
      'rahma',
      'الرحمة',
      'annas',
      'الناس',
      'azhari',
      'الأزهري',
      'islam',
      'إسلام',
      'اسلام',
      'hidaya',
      'الهداية',
      'karma',
      'الكرمة',
      'sat-7',
      'sat7',
      'ctv',
      'aghapy',
      'أغابي',
      'church',
      'كنيسة',
      'noursat',
      'نورسات',
      'miracle',
      'معجزة',
    ]),
    ChannelCategory('news', 'أخبار', 1, [
      'news',
      'نيوز',
      'أخبار',
      'اخبار',
      'إخبار',
      'jazeera',
      'الجزيرة',
      'arabiya',
      'العربية',
      'hadath',
      'الحدث',
      'alhurra',
      'الحرة',
      'mubasher',
      'مباشر',
      'cnn',
      'bbc',
      'france 24',
      'france24',
      'فرانس',
      'sky news',
      'سكاي',
      'rt arabic',
      'ghad',
      'الغد',
      'mayadeen',
      'الميادين',
      'qahera news',
      'القاهرة الإخبارية',
      'ikhbariya',
      'الإخبارية',
    ]),
    ChannelCategory('sports', 'رياضة', 4, [
      'sport',
      'سبورت',
      'رياض',
      'bein',
      'بي ان',
      'kass',
      'الكاس',
      'ssc',
      'ontime',
      'on time',
      'اون تايم',
      'dubai racing',
      'yas',
      'ياس',
      'ad sport',
      'eurosport',
      'match',
      'ماتش',
      'football',
      'كورة',
      'كرة',
      'ahly',
      'الأهلي',
      'الاهلي',
      'zamalek',
      'الزمالك',
      'arryadia',
      'الرياضية',
      'nile sport',
      'النيل للرياضة',
    ]),
    ChannelCategory('kids', 'أطفال', 16, [
      'kids',
      'kid ',
      'cartoon',
      'كرتون',
      'toon',
      'أطفال',
      'اطفال',
      'baby',
      'بيبي',
      'toyor',
      'طيور',
      'karameesh',
      'كراميش',
      'baraem',
      'براعم',
      'jeem',
      'جيم',
      'nick',
      'نيك',
      'disney',
      'ديزني',
      'majid',
      'ماجد',
      'boomerang',
      'بوميرانج',
      'junior',
      'جونيور',
      'spacetoon',
      'سبيستون',
      'سبيس تون',
      'cn arabia',
      'mickey',
      'semsem',
      'سمسم',
    ]),
    ChannelCategory('movies', 'أفلام', 8, [
      'movie',
      'film',
      'cinema',
      'سينما',
      'أفلام',
      'افلام',
      'aflam',
      'فيلم',
      'action',
      'أكشن',
      'اكشن',
      'max',
      'ماكس',
      'hbo',
      'starz',
      'cine',
      'osn',
      'bollywood',
      'بوليوود',
      'zee alwan',
      'zee aflam',
      'rotana classic',
      'روتانا كلاسيك',
    ]),
    ChannelCategory('drama', 'مسلسلات ودراما', 0, [
      'drama',
      'دراما',
      'مسلسل',
      'series',
      'hekayat',
      'حكايات',
      'turk',
      'ترك',
      'novela',
      'comedy',
      'كوميدي',
      'كوميدى',
      'zaman',
      'زمان',
      'masrahiyat',
      'مسرح',
    ]),
    ChannelCategory('music', 'أغاني وموسيقى', 32, [
      'music',
      'موسيقى',
      'موسيقي',
      'mazzika',
      'مزيكا',
      'melody',
      'ميلودي',
      'clip',
      'كليب',
      'أغاني',
      'اغاني',
      'mtv',
      'wanasah',
      'ونسة',
      'mazaj',
      'مزاج',
      'nogoum',
      'نجوم',
      'tarab',
      'طرب',
      'shaabi',
      'شعبي',
      'fm',
      'radio',
      'راديو',
      'إذاعة',
      'اذاعة',
    ]),
    ChannelCategory('docs', 'وثائقية وعلوم', 2, [
      'documentary',
      'وثائقي',
      'وثائقية',
      'discovery',
      'ديسكفري',
      'ديسكفرى',
      'nat geo',
      'national geographic',
      'ناشيونال',
      'جيوغرافيك',
      'animal',
      'history',
      'هيستوري',
      'science',
      'علوم',
      'nature',
      'طبيعة',
    ]),
    ChannelCategory('cooking', 'طبخ ومنوعات', 64, [
      'cook',
      'طبخ',
      'sofra',
      'سفرة',
      'fatafeat',
      'فتافيت',
      'food',
      'chef',
      'شيف',
      'مطبخ',
      'fashion',
      'موضة',
      'lifestyle',
    ]),
    ChannelCategory('economy', 'اقتصاد', 128, [
      'business',
      'بيزنس',
      'economy',
      'اقتصاد',
      'cnbc',
      'bloomberg',
      'بلومبرغ',
      'finance',
      'البورصة',
      'bourse',
    ]),
  ];

  /// First category whose words appear in [name] (tatweel ignored), or null.
  static ChannelCategory? of(String name) {
    final low = ' ${name.replaceAll('ـ', '').toLowerCase()} ';
    for (final c in all) {
      if (c.matches(low)) return c;
    }
    return null;
  }

  /// Orders [list] by [order] (category ids); other channels keep their
  /// relative order and go last. Returns how many channels were recognised.
  static int sort(List<Channel> list, List<String> order) {
    final rank = {for (var i = 0; i < order.length; i++) order[i]: i};
    final indexed = [for (var i = 0; i < list.length; i++) (i, list[i], rank[of(list[i].name)?.id] ?? order.length)];
    indexed.sort((a, b) => a.$3 != b.$3 ? a.$3.compareTo(b.$3) : a.$1.compareTo(b.$1));
    list
      ..clear()
      ..addAll(indexed.map((e) => e.$2));
    return indexed.where((e) => e.$3 < order.length).length;
  }

  /// Count of channels per category id ('' = not recognised).
  static Map<String, int> counts(Iterable<Channel> channels) {
    final m = <String, int>{};
    for (final c in channels) {
      final id = of(c.name)?.id ?? '';
      m[id] = (m[id] ?? 0) + 1;
    }
    return m;
  }
}

/// Puts each recognised channel in its category's favourite group. With
/// [replace], other group bits are cleared first. Returns channels changed.
int assignFavoritesByCategory(Iterable<Channel> channels, {bool replace = false}) {
  var n = 0;
  for (final c in channels) {
    final current = c.favoriteMask;
    if (current == null) continue;
    final bit = ChannelCategories.of(c.name)?.favoriteBit ?? 0;
    final next = (replace ? 0 : current) | bit;
    if (next != current) {
      c.favoriteMask = next;
      n++;
    }
  }
  return n;
}
