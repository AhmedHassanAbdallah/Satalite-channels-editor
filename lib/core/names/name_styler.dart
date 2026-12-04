import '../models/receiver_database.dart';

/// Arabic elongation (kashida, U+0640) and name clean-up. Tatweel exists in
/// both receiver codecs (Windows-1256 0xDC, ISO-8859-6 0xE0).
class NameStyler {
  static const String tatweel = 'ـ';

  /// Letters that join the letter after them (so a tatweel can follow).
  static const String _joinsNext = 'بتثجحخسشصضطظعغفقكلمنهيئى';

  static bool _isArabicLetter(int c) => c >= 0x0621 && c <= 0x064A;

  static bool hasArabic(String s) => s.runes.any(_isArabicLetter);

  /// [s] without tatweel and with single spaces.
  static String removeElongation(String s) => s.replaceAll(tatweel, '').replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Lengthens an Arabic name to [target] characters (never more than [max])
  /// by spreading tatweel evenly between joining letters. Latin names, and
  /// names already at least [target] long, come back without old tatweel.
  static String elongate(String s, int target, {int max = 40}) {
    final base = removeElongation(s);
    if (target > max) target = max;
    final need = target - base.length;
    if (need <= 0 || !hasArabic(base)) return base;
    final slots = <int>[];
    for (var i = 0; i + 1 < base.length; i++) {
      if (_joinsNext.contains(base[i]) && _isArabicLetter(base.codeUnitAt(i + 1))) slots.add(i);
    }
    if (slots.isEmpty) return base;
    final counts = List.filled(slots.length, need ~/ slots.length);
    final extra = need % slots.length;
    for (var k = 0; k < extra; k++) {
      counts[((k + 0.5) * slots.length / extra).floor() % slots.length]++;
    }
    final out = StringBuffer();
    var si = 0;
    for (var i = 0; i < base.length; i++) {
      out.write(base[i]);
      if (si < slots.length && slots[si] == i) {
        out.write(tatweel * counts[si]);
        si++;
      }
    }
    return out.toString();
  }

  /// Tidy name: no control characters or doubled spaces, Persian yeh/kaf as
  /// Arabic, and (with [fixCaps]) "ROTANA CINEMA" → "Rotana Cinema" for
  /// all-caps words longer than 3 letters ("MBC", "BBC" stay).
  static String clean(String s, {bool fixCaps = true}) {
    var t = s
        .replaceAll(RegExp(r'[\u0000-\u001F\u007F-\u009F]'), ' ')
        .replaceAll('ی', 'ي')
        .replaceAll('ک', 'ك')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (fixCaps) {
      t = t.split(' ').map((w) {
        if (w.length > 3 && RegExp(r'^[A-Z]+$').hasMatch(w)) return w[0] + w.substring(1).toLowerCase();
        return w;
      }).join(' ');
    }
    return t;
  }
}

/// What a styling run changed.
class StyleReport {
  final int changed;
  const StyleReport(this.changed);
}

enum NameStyle { elongate, removeElongation, clean }

/// Applies [style] to [channels]; names are kept within [maxChars].
StyleReport applyNameStyle(
  Iterable<Channel> channels,
  NameStyle style, {
  int target = 20,
  int maxChars = 40,
}) {
  var n = 0;
  for (final c in channels) {
    final String next;
    switch (style) {
      case NameStyle.elongate:
        next = NameStyler.elongate(c.name, target, max: maxChars);
      case NameStyle.removeElongation:
        next = NameStyler.removeElongation(c.name);
      case NameStyle.clean:
        next = NameStyler.clean(c.name);
    }
    final fitted = next.length > maxChars ? next.substring(0, maxChars).trimRight() : next;
    if (fitted != c.name && fitted.isNotEmpty) {
      c.name = fitted;
      n++;
    }
  }
  return StyleReport(n);
}
