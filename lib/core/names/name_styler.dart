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

  /// Approximate width of one character on the receivers' on-screen Arabic
  /// font (tatweel 6, space 4, narrow letters 5, wide letters 8, others 7).
  static int glyphWidth(String c) {
    if (c == tatweel) return 6;
    if (c == ' ') return 4;
    if ('اأإآدذرزوؤءةى'.contains(c)) return 5;
    if ('معغحخجه'.contains(c)) return 8;
    return 7;
  }

  /// Approximate on-screen width of [s], tatweel included.
  static int displayWidth(String s) {
    var w = 0;
    for (final r in s.runes) {
      w += glyphWidth(String.fromCharCode(r));
    }
    return w;
  }

  /// Lengthens an Arabic name until its on-screen width reaches about
  /// [width] (see [displayWidth]), so names look the same length on the
  /// receiver even when their letters differ.
  static String elongateToWidth(String s, int width, {int max = 40}) {
    final base = removeElongation(s);
    final need = ((width - displayWidth(base)) / glyphWidth(tatweel)).round();
    return need <= 0 ? base : elongate(base, base.length + need, max: max);
  }

  /// Lengthens each Arabic name by [factor] of its own length (1.5 = half
  /// as long again).
  static String elongateBy(String s, double factor, {int max = 40}) {
    final base = removeElongation(s);
    return elongate(base, (base.length * factor).round(), max: max);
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

/// How [NameStyle.elongate] measures: letters (a fixed length), on-screen
/// width ([NameStyler.displayWidth] units), or a ratio of each name's own
/// length (target / 10: 15 = 1.5×).
enum ElongateMode { length, width, ratio }

/// The elongated form of [name] for [mode] and [target].
String elongateName(String name, ElongateMode mode, int target, {int max = 40}) => switch (mode) {
      ElongateMode.length => NameStyler.elongate(name, target, max: max),
      ElongateMode.width => NameStyler.elongateToWidth(name, target, max: max),
      ElongateMode.ratio => NameStyler.elongateBy(name, target / 10, max: max),
    };

/// Applies [style] to [channels]; names are kept within [maxChars].
StyleReport applyNameStyle(
  Iterable<Channel> channels,
  NameStyle style, {
  int target = 20,
  int maxChars = 40,
  ElongateMode mode = ElongateMode.length,
}) {
  var n = 0;
  for (final c in channels) {
    final String next;
    switch (style) {
      case NameStyle.elongate:
        next = elongateName(c.name, mode, target, max: maxChars);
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
