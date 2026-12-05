import 'dart:convert';
import 'dart:typed_data';

import '../../core/models/receiver_database.dart';

/// HiSilicon receivers: `channel_list.xml`, one element per line:
/// `<sat name angle LNB>` with `<TP freq symbolrate polar/>` lines inside
/// `<satellite>`, then `<channel name service_id angel freq symbolrate
/// polar .../>` lines inside `<dvbs_video_list>` and `<dvbs_radio_list>`.
///
/// Every line is written back as it was; a renamed channel or satellite gets
/// only its `name="..."` value replaced, and the channel lines follow the
/// edited order. Nothing changed = the original bytes.
class HisiliconXmlParser implements ReceiverFormatPlugin {
  @override
  String get formatId => 'hisilicon_xml';

  @override
  String get displayName => 'HiSilicon (channel_list.xml)';

  @override
  int get maxNameChars => 40;

  @override
  int get maxSatelliteNameChars => 24;

  @override
  bool get satelliteNameAllowsArabic => true;

  @override
  bool canParse(Uint8List bytes) {
    if (bytes.length < 64) return false;
    final head = utf8.decode(bytes.sublist(0, bytes.length < 4096 ? bytes.length : 4096), allowMalformed: true);
    if (!head.contains('<LIST>')) return false;
    return utf8.decode(bytes, allowMalformed: true).contains('dvbs_video_list');
  }

  static final RegExp _attr = RegExp(r'([A-Za-z_0-9]+)="([^"]*)"');

  static String attr(String line, String key) {
    for (final m in _attr.allMatches(line)) {
      if (m[1] == key) return unescape(m[2]!);
    }
    return '';
  }

  static int _attrInt(String line, String key) => int.tryParse(attr(line, key)) ?? 0;

  static String unescape(String s) => s
      .replaceAll('&quot;', '"')
      .replaceAll('&gt;', '>')
      .replaceAll('&lt;', '<')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  static String escape(String s) =>
      s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

  /// [line] with the value of [key] replaced (first occurrence only).
  static String setAttr(String line, String key, String value) {
    final m = RegExp('(^|\\s)${RegExp.escape(key)}="[^"]*"').firstMatch(line);
    if (m == null) return line;
    return line.replaceRange(m.start, m.end, '${m[1]}$key="${escape(value)}"');
  }

  /// "7.0W" → -7.0, "26.0E" → 26.0.
  static double? angle(String s) {
    final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*([EW])', caseSensitive: false).firstMatch(s);
    if (m == null) return null;
    final v = double.parse(m[1]!);
    return m[2]!.toUpperCase() == 'W' ? -v : v;
  }

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final lines = text.split('\n');
    final pieces = <Object>[]; // String lines, or the markers 'TV' / 'RADIO'
    final sats = <Satellite>[];
    final satLine = <int, int>{}; // satellite id → index in pieces
    final angels = <String, int>{}; // angle text → satellite id
    final tps = <Transponder>[];
    final tpKey = <String, int>{};
    final tv = <Channel>[];
    final radio = <Channel>[];
    var mode = '';
    var inSatellites = false;

    int satFor(String angel) {
      final known = angels[angel];
      if (known != null) return known;
      return -1;
    }

    for (final line in lines) {
      final t = line.trim();
      if (t == '<satellite>') inSatellites = true;
      if (t == '</satellite>') inSatellites = false;
      if (inSatellites && t.startsWith('<sat ')) {
        final id = sats.length;
        final name = attr(t, 'name');
        sats.add(Satellite(
          id: id,
          name: name,
          rawBytes: Uint8List(0),
          extraJson: {'name': name},
          orbitalPosition: angle(attr(t, 'angle')),
        ));
        angels.putIfAbsent(attr(t, 'angle'), () => id);
        satLine[id] = pieces.length;
        pieces.add(line);
        continue;
      }
      if (t.startsWith('<dvbs_video_list')) mode = 'tv';
      if (t.startsWith('<dvbs_radio_list')) mode = 'radio';
      if (t.startsWith('</dvbs_video_list') || t.startsWith('</dvbs_radio_list')) mode = '';
      if (t.startsWith('<channel ') && mode.isNotEmpty) {
        final isRadio = mode == 'radio';
        final list = isRadio ? radio : tv;
        if (list.isEmpty) pieces.add(isRadio ? 'RADIO' : 'TV');
        final sat = satFor(attr(t, 'angel'));
        final key = '$sat/${attr(t, 'freq')}/${attr(t, 'symbolrate')}/${attr(t, 'polar')}';
        final tpId = tpKey.putIfAbsent(key, () {
          final pol = attr(t, 'polar').toUpperCase();
          tps.add(Transponder(
            id: tps.length,
            satId: sat,
            frequencyMhz: _attrInt(t, 'freq'),
            symbolRate: _attrInt(t, 'symbolrate'),
            polarity: pol == 'V' ? Polarity.vertical : Polarity.horizontal,
            flags: 0,
            rawRecord: Uint8List(0),
          ));
          return tps.length - 1;
        });
        final name = attr(t, 'name');
        list.add(Channel(
          originalIndex: tv.length + radio.length,
          name: name,
          vpid: _attrInt(t, 'video'),
          pcrPid: _attrInt(t, 'pcr'),
          sid: _attrInt(t, 'service_id'),
          pmtPid: _attrInt(t, 'pmt'),
          tpId: tpId,
          isRadio: isRadio,
          rawRecord: Uint8List(0),
          extraJson: {'line': line, 'name': name},
          scrambled: attr(t, 'ca_type').isEmpty ? null : _attrInt(t, 'ca_type') != 0,
        ));
        continue;
      }
      pieces.add(line);
    }
    if (tv.isEmpty && radio.isEmpty) throw const FormatException('ملف HiSilicon من غير قنوات.');
    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: 'HiSilicon XML',
      sourceFileName: fileName,
      rawFileHeader: Uint8List(0),
      satellites: sats,
      transponders: tps,
      tvChannels: tv,
      radioChannels: radio,
      rawTailSection: Uint8List(0),
      formatMeta: {'original': bytes, 'pieces': pieces, 'satLine': satLine},
    );
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final pieces = List<Object>.from(db.formatMeta['pieces'] as List);
    final satLine = db.formatMeta['satLine'] as Map<int, int>;
    for (final s in db.satellites) {
      final name = s.name.trim();
      if (name == s.extraJson!['name']) continue;
      final i = satLine[s.id]!;
      pieces[i] = setAttr(pieces[i] as String, 'name', name);
    }
    String line(Channel c) {
      final orig = c.extraJson!['line'] as String;
      return c.name == c.extraJson!['name'] ? orig : setAttr(orig, 'name', c.name);
    }

    final out = <String>[];
    var tvDone = false, radioDone = false;
    for (final p in pieces) {
      if (p == 'TV') {
        out.addAll(db.tvChannels.map(line));
        tvDone = true;
      } else if (p == 'RADIO') {
        out.addAll(db.radioChannels.map(line));
        radioDone = true;
      } else {
        out.add(p as String);
      }
    }
    if (!tvDone && db.tvChannels.isNotEmpty || !radioDone && db.radioChannels.isNotEmpty) {
      throw StateError('HiSilicon: channel list position lost');
    }
    final bytes = Uint8List.fromList(utf8.encode(out.join('\n')));
    final original = db.formatMeta['original'] as Uint8List;
    if (bytes.length == original.length) {
      var same = true;
      for (var i = 0; i < bytes.length && same; i++) {
        same = bytes[i] == original[i];
      }
      if (same) return original;
    }
    return bytes;
  }
}
