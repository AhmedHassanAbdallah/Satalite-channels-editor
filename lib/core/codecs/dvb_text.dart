import 'dart:convert';
import 'dart:typed_data';

import 'arabic_codecs.dart';

/// DVB SI text (ETSI EN 300 468, Annex A), as Sunplus receivers store names:
/// an optional first byte selects the table — 0x02 = Arabic ISO-8859-6,
/// 0x01–0x0B other ISO-8859 tables, 0x11 = UCS-2, 0x15 = UTF-8. Text without
/// a selector is UTF-8 when valid, otherwise Latin-1.
class DvbText {
  /// Decodes [bytes] (already cut at the terminator). Never throws.
  static String decode(List<int> bytes) {
    if (bytes.isEmpty) return '';
    final first = bytes[0];
    final rest = bytes.sublist(1);
    String text;
    if (first == 0x02) {
      // NET-1TN-LED builds put UTF-8 after the Arabic selector.
      text = isUtf8Arabic(rest) ? utf8.decode(_wholeUtf8(rest)) : Iso88596Codec.decode(rest);
    } else if (first >= 0x01 && first <= 0x0B) {
      text = latin1.decode(rest.map((b) => b & 0xFF).toList());
    } else if (first == 0x10 && bytes.length >= 3) {
      text = bytes[2] == 6 ? Iso88596Codec.decode(bytes.sublist(3)) : latin1.decode(bytes.sublist(3));
    } else if (first == 0x11) {
      final codes = <int>[];
      for (var i = 0; i + 1 < rest.length; i += 2) {
        codes.add((rest[i] << 8) | rest[i + 1]);
      }
      text = String.fromCharCodes(codes);
    } else if (first == 0x15) {
      text = utf8.decode(rest, allowMalformed: true);
    } else if (first == 0x1F && bytes.length >= 2) {
      text = latin1.decode(bytes.sublist(2));
    } else if (first < 0x20) {
      text = latin1.decode(rest);
    } else {
      text = _utf8OrLatin1(bytes);
    }
    return _clean(text);
  }

  /// Bytes of the text in a fixed field: up to the NUL (two NULs for UCS-2).
  static Uint8List fieldBytes(Uint8List rec, int start, int length) {
    final end = start + length;
    if (rec[start] == 0x11) {
      var e = start + 1;
      while (e + 1 < end && !(rec[e] == 0 && rec[e + 1] == 0)) {
        e += 2;
      }
      return Uint8List.fromList(rec.sublist(start, e < end ? e : end));
    }
    var e = start;
    while (e < end && rec[e] != 0) {
      e++;
    }
    return Uint8List.fromList(rec.sublist(start, e));
  }

  /// Valid UTF-8 (a character cut by the field end is allowed) with Arabic.
  static bool isUtf8Arabic(List<int> bytes) {
    try {
      return containsArabic(utf8.decode(_wholeUtf8(bytes)));
    } on FormatException {
      return false;
    }
  }

  /// [bytes] without a multi-byte character cut by the end of the field.
  static List<int> _wholeUtf8(List<int> bytes) {
    var end = bytes.length;
    var back = 0;
    while (back < 3 && end - back - 1 >= 0 && (bytes[end - back - 1] & 0xC0) == 0x80) {
      back++;
    }
    final i = end - back - 1;
    if (i >= 0 && bytes[i] >= 0xC0) {
      final need = bytes[i] >= 0xF0 ? 4 : (bytes[i] >= 0xE0 ? 3 : 2);
      if (back + 1 < need) end = i;
    }
    return bytes.sublist(0, end);
  }

  /// [enc] shortened to [max] bytes without splitting a UTF-8 character.
  static Uint8List cut(Uint8List enc, int max) {
    if (enc.length <= max) return enc;
    var end = max;
    final utf8Text = enc.any((b) => b >= 0xC0) && isUtf8Arabic(enc.first == 0x02 ? enc.sublist(1) : enc);
    if (utf8Text) {
      while (end > 0 && (enc[end] & 0xC0) == 0x80) {
        end--;
      }
    }
    return enc.sublist(0, end);
  }

  static String _utf8OrLatin1(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      // A fixed-size field can cut the last multi-byte character.
      for (var n = 1; n <= 3 && n < bytes.length; n++) {
        try {
          return utf8.decode(bytes.sublist(0, bytes.length - n));
        } on FormatException {
          continue;
        }
      }
      return latin1.decode(bytes);
    }
  }

  /// Drops DVB control codes (0x80–0x9F, 0x8A = line break) and control characters.
  static String _clean(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      if (r == 0x8A) {
        b.write(' ');
      } else if (r < 0x20 || (r >= 0x80 && r <= 0x9F)) {
        continue;
      } else {
        b.writeCharCode(r);
      }
    }
    return b.toString();
  }

  /// Bytes for [name]: Latin keeps an existing single-byte table marker,
  /// Arabic is 0x02 + ISO-8859-6 (as most receivers write it), or UTF-8
  /// ([utf8Arabic], with 0x02 first when [utf8Marker]) for builds that use it.
  static Uint8List encode(String name, {int? originalMarker, bool utf8Arabic = false, bool utf8Marker = false}) {
    if (containsArabic(name)) {
      if (utf8Arabic) return Uint8List.fromList([if (utf8Marker) 0x02, ...utf8.encode(name)]);
      return Uint8List.fromList([0x02, ...Iso88596Codec.encode(name)]);
    }
    final body = [for (final c in name.codeUnits) c < 0x80 ? c : 0x3F];
    final keep = originalMarker != null && originalMarker >= 0x01 && originalMarker <= 0x0B;
    return Uint8List.fromList([if (keep) originalMarker, ...body]);
  }
}
