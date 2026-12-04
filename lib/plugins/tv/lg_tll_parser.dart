import 'dart:convert';
import 'dart:typed_data';

import '../../core/models/receiver_database.dart';

/// LG smart TVs: `GlobalClone00001.TLL`, an XML text file. Two shapes:
/// `<CHANNEL><DTV><ITEM>...</ITEM>` blocks (name in `<vchName>`, number in
/// `<prNum>`, radio when bit 0x4000 of the number is set), or a JSON object
/// inside `<legacybroadcast>` with a `channelList`.
///
/// Names without `<hexVchName>` are stored byte-swapped (the name's bytes —
/// ASCII, or UTF-16BE for other letters — with every byte pair swapped, read
/// as UTF-16BE); with `<hexVchName>` they are plain text plus a hex UTF-8 copy.
/// Edits replace only those tags; moving or deleting renumbers the list.
/// Nothing changed = the original bytes. Experimental: not yet confirmed on a TV.
class LgTllParser implements ReceiverFormatPlugin {
  @override
  String get formatId => 'lg_tll';

  @override
  String get displayName => 'LG TV (.TLL)';

  @override
  int get maxNameChars => 32;

  @override
  int get maxSatelliteNameChars => 0;

  @override
  bool get satelliteNameAllowsArabic => false;

  @override
  bool canParse(Uint8List bytes) {
    if (bytes.length < 32) return false;
    final head = utf8.decode(bytes.sublist(0, bytes.length < 4096 ? bytes.length : 4096), allowMalformed: true);
    return head.contains('<TLLDATA>') && head.contains('<ModelInfo>');
  }

  static final RegExp _item = RegExp(r'<ITEM>.*?</ITEM>', dotAll: true);

  static String? tag(String raw, String name) =>
      RegExp('<$name[^>]*>(.*?)</$name>', dotAll: true).firstMatch(raw)?.group(1);

  static String replaceTag(String raw, String name, String value) {
    final m = RegExp('(<$name[^>]*>)(.*?)(</$name>)', dotAll: true).firstMatch(raw);
    if (m == null) return raw;
    return raw.replaceRange(m.start, m.end, '${m[1]}$value${m[3]}');
  }

  static String _unescape(String s) => s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&');
  static String _escape(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

  static List<int> _utf16be(String s) => [
        for (final u in s.codeUnits) ...[u >> 8, u & 0xFF],
      ];

  static String _fromUtf16be(List<int> b) =>
      String.fromCharCodes([for (var i = 0; i + 1 < b.length; i += 2) (b[i] << 8) | b[i + 1]]);

  static void _swap(List<int> b) {
    for (var i = 0; i + 1 < b.length; i += 2) {
      final x = b[i];
      b[i] = b[i + 1];
      b[i + 1] = x;
    }
  }

  static String _stripPadding(String s) {
    var end = s.length;
    while (end > 0 && s.codeUnitAt(end - 1) == 0) {
      end--;
    }
    return s.substring(0, end).trim();
  }

  static bool _looksSwapped(String s) {
    if (s.isEmpty) return false;
    final wide = s.codeUnits.where((c) => c >= 0x2E00).length;
    return wide * 2 >= s.length;
  }

  /// Text of a byte-swapped name.
  static String swapDecode(String encoded) {
    final b = _utf16be(encoded);
    _swap(b);
    final utf16 = _fromUtf16be(b);
    if (!_looksSwapped(utf16)) return utf16;
    try {
      final packed = utf8.decode(b);
      if (!_looksSwapped(packed)) return packed;
    } on FormatException {
      // not UTF-8
    }
    return utf16;
  }

  /// Byte-swapped form of [name] (ASCII bytes, or UTF-16BE for other letters).
  static (String, int) swapEncode(String name) {
    final List<int> bytes = name.codeUnits.every((c) => c < 0x80) ? name.codeUnits : _utf16be(name);
    final copy = [...bytes, if (bytes.length.isOdd) 0];
    _swap(copy);
    return (_fromUtf16be(copy), bytes.length);
  }

  static String readable(String name) {
    final clean = _stripPadding(name);
    if (!_looksSwapped(clean)) return clean;
    final decoded = _stripPadding(swapDecode(clean));
    return _looksSwapped(decoded) ? clean : decoded;
  }

  static String _hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0').toUpperCase()).join();

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final s = utf8.decode(bytes, allowMalformed: true);
    final legacy = s.indexOf('<legacybroadcast>');
    final channelTag = s.indexOf('<CHANNEL>');
    final tv = <Channel>[];
    final radio = <Channel>[];
    final meta = <String, dynamic>{'original': bytes};

    void add(String name, int number, Map<String, dynamic> extra, {bool? hidden}) {
      final isRadio = (number & 0x4000) != 0;
      final list = isRadio ? radio : tv;
      list.add(Channel(
        originalIndex: tv.length + radio.length,
        name: name,
        vpid: 0,
        pcrPid: 0,
        sid: 0,
        pmtPid: 0,
        tpId: -1,
        isRadio: isRadio,
        rawRecord: Uint8List(0),
        extraJson: {...extra, 'name': name, 'number': number, 'hidden': hidden},
        hidden: hidden,
      ));
    }

    if (legacy >= 0 && (channelTag < 0 || legacy > channelTag)) {
      final start = legacy + '<legacybroadcast>'.length;
      final end = s.indexOf('</legacybroadcast>', start);
      if (end < 0) throw const FormatException('ملف LG مش مفهوم.');
      final root = jsonDecode(s.substring(start, end));
      final list = root is Map ? root['channelList'] : null;
      if (list is! List) throw const FormatException('ملف LG من غير قنوات.');
      meta.addAll({'json': root, 'prefix': s.substring(0, start), 'suffix': s.substring(end)});
      for (final o in list) {
        if (o is! Map) continue;
        add(readable('${o['channelName'] ?? ''}'), (o['majorNumber'] as num?)?.toInt() ?? 0, {'obj': o},
            hidden: o['Invisible'] is bool ? o['Invisible'] as bool : null);
      }
    } else {
      final dtv = channelTag < 0 ? -1 : s.indexOf('<DTV>', channelTag);
      final dtvEnd = dtv < 0 ? -1 : s.indexOf('</DTV>', dtv);
      if (dtv < 0 || dtvEnd < 0) throw const FormatException('ملف LG مش مفهوم.');
      final section = s.substring(dtv, dtvEnd);
      final spans = _item.allMatches(section).toList();
      if (spans.isEmpty) throw const FormatException('ملف LG من غير قنوات.');
      for (var i = 0; i < spans.length; i++) {
        // An item keeps the text up to the next item (spacing, line breaks).
        final rawEnd = i + 1 < spans.length ? spans[i + 1].start : spans[i].end;
        final raw = section.substring(spans[i].start, rawEnd);
        final hex = tag(raw, 'hexVchName');
        final value = _unescape(tag(raw, 'vchName') ?? '');
        final name = readable(hex != null ? value : swapDecode(value));
        final invisible = int.tryParse(tag(raw, 'isInvisable') ?? '');
        add(name, int.tryParse(tag(raw, 'prNum') ?? '') ?? 0, {'raw': raw},
            hidden: invisible == null ? null : invisible != 0);
      }
      meta.addAll({
        'prefix': s.substring(0, dtv + spans.first.start),
        'suffix': s.substring(dtv + spans.last.end),
      });
    }
    if (tv.isEmpty && radio.isEmpty) throw const FormatException('ملف LG من غير قنوات.');
    meta['order'] = [...tv, ...radio].map((c) => c.originalIndex).toList();
    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: 'LG TV (.TLL)',
      sourceFileName: fileName,
      rawFileHeader: Uint8List(0),
      satellites: [],
      transponders: [],
      tvChannels: tv,
      radioChannels: radio,
      rawTailSection: Uint8List(0),
      formatMeta: meta,
    );
  }

  /// Item text with a new name.
  static String renameItem(String raw, String name) {
    if (tag(raw, 'hexVchName') != null) {
      final b = utf8.encode(name);
      raw = replaceTag(raw, 'hexVchName', _hex(b));
      raw = replaceTag(raw, 'notConvertedLengthOfVchName', '${b.length}');
      raw = replaceTag(raw, 'lengthOfVchName', '${b.length}');
      return replaceTag(raw, 'vchName', _escape(name));
    }
    final (encoded, length) = swapEncode(name);
    raw = replaceTag(raw, 'vchName', _escape(encoded));
    return replaceTag(raw, 'lengthOfVchName', '$length');
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final all = db.allChannels;
    final order = db.formatMeta['order'] as List<int>;
    final moved = all.length != order.length ||
        [for (var i = 0; i < all.length; i++) all[i].originalIndex != order[i]].any((x) => x);
    final renamed = all.any((c) => c.name != c.extraJson!['name']);
    final hid = all.any((c) => c.hidden != c.extraJson!['hidden']);
    if (!moved && !renamed && !hid) return db.formatMeta['original'] as Uint8List;

    // New numbers: each list counts up from its lowest original number.
    final numbers = <Channel, int>{};
    for (final list in [db.tvChannels, db.radioChannels]) {
      if (list.isEmpty) continue;
      final radioBit = list.first.isRadio ? 0x4000 : 0;
      var base = list.map((c) => (c.extraJson!['number'] as int) & 0x3FFF).reduce((a, b) => a < b ? a : b);
      if (base <= 0) base = 1;
      for (var i = 0; i < list.length; i++) {
        numbers[list[i]] = moved ? radioBit + base + i : list[i].extraJson!['number'] as int;
      }
    }

    final prefix = db.formatMeta['prefix'] as String;
    final suffix = db.formatMeta['suffix'] as String;
    if (db.formatMeta.containsKey('json')) {
      final root = db.formatMeta['json'] as Map;
      root['channelList'] = [
        for (final c in all)
          () {
            final o = c.extraJson!['obj'] as Map;
            if (c.name != c.extraJson!['name']) {
              o['channelName'] = c.name;
              final b = utf8.encode(c.name);
              var n = b.length < 32 ? b.length : 32;
              while (n > 0 && n < b.length && (b[n] & 0xC0) == 0x80) {
                n--;
              }
              o['chNameBase64'] = base64.encode([...b.sublist(0, n), ...List.filled(32 - n, 0)]);
            }
            o['majorNumber'] = numbers[c];
            if (c.hidden != null && c.hidden != c.extraJson!['hidden']) o['Invisible'] = c.hidden;
            return o;
          }(),
      ];
      return Uint8List.fromList(utf8.encode(prefix + jsonEncode(root) + suffix));
    }

    final out = StringBuffer(prefix);
    for (final c in all) {
      var raw = c.extraJson!['raw'] as String;
      if (c.name != c.extraJson!['name']) raw = renameItem(raw, c.name);
      if (numbers[c] != c.extraJson!['number']) raw = replaceTag(raw, 'prNum', '${numbers[c]}');
      if (c.hidden != null && c.hidden != c.extraJson!['hidden']) {
        raw = replaceTag(raw, 'isInvisable', c.hidden! ? '1' : '0');
      }
      out.write(raw);
    }
    out.write(suffix);
    return Uint8List.fromList(utf8.encode(out.toString()));
  }
}
