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
      text = Iso88596Codec.decode(rest);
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
  /// Arabic is 0x02 + ISO-8859-6 (as the receivers write it).
  static Uint8List encode(String name, {int? originalMarker}) {
    if (containsArabic(name)) {
      return Uint8List.fromList([0x02, ...Iso88596Codec.encode(name)]);
    }
    final body = [for (final c in name.codeUnits) c < 0x80 ? c : 0x3F];
    final keep = originalMarker != null && originalMarker >= 0x01 && originalMarker <= 0x0B;
    return Uint8List.fromList([if (keep) originalMarker, ...body]);
  }
}
