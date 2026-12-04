import '../arabize/arabizer.dart';

/// Channel logo addresses (assets/data/channel_logos.json, built weekly from
/// the public iptv-org database by tool/build_logo_index.py).
class ChannelLogos {
  final Map<String, String> _byKey;
  final ChannelNameDictionary? dictionary;

  ChannelLogos(this._byKey, {this.dictionary});

  factory ChannelLogos.fromJson(Map<String, dynamic> j, {ChannelNameDictionary? dictionary}) => ChannelLogos(
        {for (final e in ((j['logos'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
        dictionary: dictionary,
      );

  int get size => _byKey.length;

  static final RegExp _tail = RegExp(r'(fhd|uhd|hd|sd|4k|tv|channel)$');

  /// Lookup key: latinKey without quality and "tv" endings.
  static String key(String name) {
    var k = ChannelNameDictionary.latinKey(name.replaceAll('ـ', ''));
    for (var i = 0; i < 3; i++) {
      final m = _tail.firstMatch(k);
      if (m == null || m.start < 2) break;
      k = k.substring(0, m.start);
    }
    return k;
  }

  /// Logo for [name]; Arabic names go through their dictionary spellings.
  String? urlFor(String name) {
    final direct = key(name);
    if (direct.length >= 2) {
      final hit = _byKey[direct] ?? _byKey[direct.replaceAll(RegExp(r'\d+$'), '')];
      if (hit != null) return hit;
    }
    final entry = dictionary?.byArabic(ChannelNameDictionary.arabicKey(name.replaceAll('ـ', '')));
    if (entry != null) {
      for (final l in entry.latin) {
        final hit = _byKey[key(l)];
        if (hit != null) return hit;
      }
    }
    return null;
  }
}
