import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/receiver_database.dart';

/// One audio track as KingOfSat lists it.
class KosAudio {
  final int pid;
  final AudioCodec codec;
  final String? language;

  const KosAudio(this.pid, {this.codec = AudioCodec.mpeg, this.language});

  Map<String, dynamic> toJson() => {'pid': pid, 'codec': codec.name, if (language != null) 'lang': language};

  factory KosAudio.fromJson(Map<String, dynamic> j) => KosAudio(
        (j['pid'] as num).toInt(),
        codec: AudioCodec.values.firstWhere((c) => c.name == j['codec'], orElse: () => AudioCodec.mpeg),
        language: j['lang'] as String?,
      );
}

class KosChannel {
  final String name;
  final int sid;
  final int? vpid;

  /// Null when the page does not say (most often MPEG-2).
  final VideoCodec? video;
  final bool hd;
  final List<KosAudio> audio;
  final int? pmt;
  final int? pcr;
  final int? teletext;

  /// Encryption systems ("Nagravision 3, VeriMatrix"), null = free to air.
  final String? encryption;
  final bool radio;
  final String provider;
  final String category;

  const KosChannel({
    required this.name,
    required this.sid,
    this.vpid,
    this.video,
    this.hd = false,
    this.audio = const [],
    this.pmt,
    this.pcr,
    this.teletext,
    this.encryption,
    this.radio = false,
    this.provider = '',
    this.category = '',
  });

  bool get encrypted => encryption != null;

  Map<String, dynamic> toJson() => {
        'name': name,
        'sid': sid,
        if (vpid != null) 'vpid': vpid,
        if (video != null) 'video': video!.name,
        if (hd) 'hd': true,
        'audio': [for (final a in audio) a.toJson()],
        if (pmt != null) 'pmt': pmt,
        if (pcr != null) 'pcr': pcr,
        if (teletext != null) 'txt': teletext,
        if (encryption != null) 'ca': encryption,
        if (radio) 'radio': true,
        if (provider.isNotEmpty) 'provider': provider,
        if (category.isNotEmpty) 'category': category,
      };

  factory KosChannel.fromJson(Map<String, dynamic> j) => KosChannel(
        name: j['name'] as String,
        sid: (j['sid'] as num).toInt(),
        vpid: (j['vpid'] as num?)?.toInt(),
        video: VideoCodec.values.where((v) => v.name == j['video']).firstOrNull,
        hd: j['hd'] == true,
        audio: [for (final a in (j['audio'] as List? ?? const [])) KosAudio.fromJson(a as Map<String, dynamic>)],
        pmt: (j['pmt'] as num?)?.toInt(),
        pcr: (j['pcr'] as num?)?.toInt(),
        teletext: (j['txt'] as num?)?.toInt(),
        encryption: j['ca'] as String?,
        radio: j['radio'] == true,
        provider: j['provider'] as String? ?? '',
        category: j['category'] as String? ?? '',
      );

  /// What a receiver file needs to hold this channel.
  NewChannelSpec toSpec(KosTransponder tp, {String? name}) => NewChannelSpec(
        name: name ?? this.name,
        isRadio: radio || vpid == null,
        sid: sid,
        vpid: radio ? null : vpid,
        video: video,
        audio: [for (final a in audio) NewAudioTrack(a.pid, codec: a.codec, language: a.language)],
        pcrPid: pcr,
        pmtPid: pmt,
        teletextPid: teletext,
        scrambled: encrypted,
        tsid: tp.tsid,
        networkId: tp.networkId,
        provider: provider,
      );
}

class KosTransponder {
  final String satellite;

  /// MHz, as listed (10815.00, 11449.41).
  final double frequency;
  final Polarity polarity;
  final int symbolRate;
  final String standard;
  final String modulation;
  final String fec;
  final int? networkId;
  final int? tsid;
  final List<KosChannel> channels;

  const KosTransponder({
    required this.satellite,
    required this.frequency,
    required this.polarity,
    required this.symbolRate,
    this.standard = '',
    this.modulation = '',
    this.fec = '',
    this.networkId,
    this.tsid,
    this.channels = const [],
  });

  int get frequencyMhz => frequency.round();
  String get polarityLabel => polarity == Polarity.vertical ? 'V' : 'H';

  KosTransponder withChannels(List<KosChannel> list) => KosTransponder(
        satellite: satellite,
        frequency: frequency,
        polarity: polarity,
        symbolRate: symbolRate,
        standard: standard,
        modulation: modulation,
        fec: fec,
        networkId: networkId,
        tsid: tsid,
        channels: list,
      );

  Map<String, dynamic> toJson() => {
        'sat': satellite,
        'freq': frequency,
        'pol': polarityLabel,
        'sr': symbolRate,
        'std': standard,
        'mod': modulation,
        'fec': fec,
        if (networkId != null) 'nid': networkId,
        if (tsid != null) 'tsid': tsid,
        'chs': [for (final c in channels) c.toJson()],
      };

  factory KosTransponder.fromJson(Map<String, dynamic> j) => KosTransponder(
        satellite: j['sat'] as String,
        frequency: (j['freq'] as num).toDouble(),
        polarity: j['pol'] == 'V' ? Polarity.vertical : Polarity.horizontal,
        symbolRate: (j['sr'] as num).toInt(),
        standard: j['std'] as String? ?? '',
        modulation: j['mod'] as String? ?? '',
        fec: j['fec'] as String? ?? '',
        networkId: (j['nid'] as num?)?.toInt(),
        tsid: (j['tsid'] as num?)?.toInt(),
        channels: [for (final c in (j['chs'] as List? ?? const [])) KosChannel.fromJson(c as Map<String, dynamic>)],
      );
}

/// Channel lists of one orbital position from KingOfSat (en.kingofsat.net):
/// the TV page `pos-7W` and the radio page `radio-7.0W`, read on the phone
/// when the user asks, kept for 12 hours.
class KingOfSat {
  static const String site = 'https://en.kingofsat.net/';
  static const Map<String, String> _headers = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 14) SatMasterEditor',
    'Accept-Language': 'en',
  };

  /// Positions offered (KingOfSat has a page for each); east positive.
  static const List<(double, String)> positions = [
    (-7, 'نايل سات 7 غرب'),
    (-8, 'يوتل سات 8 غرب'),
    (26, 'عرب سات / بدر 26 شرق'),
    (25.5, 'سهيل سات 25.5 شرق'),
    (30.5, 'عرب سات 30.5 شرق'),
    (20, 'عرب سات 20 شرق'),
    (13, 'هوت بيرد 13 شرق'),
    (19.2, 'أسترا 19.2 شرق'),
    (42, 'ترك سات 42 شرق'),
    (52.5, 'ياه سات 52.5 شرق'),
    (-0.8, 'ثور 0.8 غرب'),
    (7, 'يوتل سات 7 شرق'),
    (10, 'يوتل سات 10 شرق'),
    (16, 'يوتل سات 16 شرق'),
    (36, 'يوتل سات 36 شرق'),
    (46, 'أذرسبيس 46 شرق'),
  ];

  /// The listed position for a satellite position of a file (±0.3°).
  static double? nearest(double? position) {
    if (position == null) return null;
    for (final (p, _) in positions) {
      if ((p - position).abs() <= 0.3) return p;
    }
    return null;
  }

  static String label(double position) =>
      positions.where((e) => e.$1 == position).map((e) => e.$2).firstOrNull ?? _tag(position, 1);

  static String _num(double p, int minDecimals) {
    final a = p.abs();
    return minDecimals == 0 && a == a.roundToDouble() ? a.toInt().toString() : a.toStringAsFixed(1);
  }

  static String _tag(double p, int minDecimals) => '${_num(p, minDecimals)}${p < 0 ? 'W' : 'E'}';

  /// "pos-7W", "pos-19.2E".
  static String tvPath(double position) => 'pos-${_tag(position, 0)}';

  /// "radio-7.0W", "radio-19.2E".
  static String radioPath(double position) => 'radio-${_tag(position, 1)}';

  final http.Client _client;
  KingOfSat({http.Client? client}) : _client = client ?? http.Client();

  /// TV and radio channels of [position], newest copy at most 12 hours
  /// old (the phone's copy is used when the site cannot be reached).
  Future<List<KosTransponder>> fetch(double position, {bool refresh = false}) async {
    final key = _tag(position, 1);
    File? cache;
    try {
      final dir = await getApplicationSupportDirectory();
      cache = File('${dir.path}/kingofsat/$key.json');
      if (!refresh && await cache.exists() && DateTime.now().difference(await cache.lastModified()).inHours < 12) {
        return decode(await cache.readAsString());
      }
    } catch (_) {
      cache = null; // no storage (tests)
    }
    try {
      final tv = parse(await _get(tvPath(position)));
      List<KosTransponder> radio;
      try {
        radio = parse(await _get(radioPath(position)), radio: true);
      } catch (_) {
        radio = const [];
      }
      final all = merge(tv, radio);
      if (all.isEmpty) throw const FormatException('الصفحة مافيهاش ترددات.');
      if (cache != null) {
        await cache.parent.create(recursive: true);
        await cache.writeAsString(encode(all));
      }
      return all;
    } catch (_) {
      if (cache != null && await cache.exists()) return decode(await cache.readAsString());
      rethrow;
    }
  }

  Future<String> _get(String path) async {
    final r = await _client.get(Uri.parse('$site$path'), headers: _headers).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw HttpException('HTTP ${r.statusCode}');
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  static String encode(List<KosTransponder> list) => jsonEncode([for (final t in list) t.toJson()]);

  static List<KosTransponder> decode(String text) =>
      [for (final t in jsonDecode(text) as List) KosTransponder.fromJson(t as Map<String, dynamic>)];

  /// Radio channels joined to the TV page's transponders.
  static List<KosTransponder> merge(List<KosTransponder> tv, List<KosTransponder> radio) {
    final out = [...tv];
    String key(KosTransponder t) => '${t.satellite}|${t.frequency}|${t.polarityLabel}';
    final at = {for (var i = 0; i < out.length; i++) key(out[i]): i};
    for (final r in radio) {
      final i = at[key(r)];
      if (i == null) {
        at[key(r)] = out.length;
        out.add(r);
      } else {
        final have = {for (final c in out[i].channels) c.sid};
        out[i] = out[i].withChannels([...out[i].channels, ...r.channels.where((c) => !have.contains(c.sid))]);
      }
    }
    return out;
  }

  // ----------------------------------------------------------------- page

  static final _tpStart = RegExp(r'<table class="frequencies-table');
  static final _cell = RegExp(r'<td([^>]*)>(.*?)</td>', dotAll: true);
  static final _row = RegExp(r'<tr data-channel-id="\d*"[^>]*>(.*?)</tr>', dotAll: true);
  static final _markup = RegExp(r'<[^>]+>');
  static final _freq = RegExp(r'(\d{4,5}(?:\.\d+)?)\s*([HVLR])');
  static final _nidTsid = RegExp(r'NID\s*(\d*)\s*-\s*TSID\s*(\d*)');
  static final _int = RegExp(r'^\s*(\d+)');

  static String _text(String html) => _unescape(html.replaceAll(_markup, ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _unescape(String s) => s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&deg;', '°')
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode(int.parse(m[1]!)));

  static int? _number(String html) {
    final m = _int.firstMatch(_text(html));
    return m == null ? null : int.parse(m[1]!);
  }

  /// Transponders and channels of a KingOfSat position page (TV, or radio
  /// with [radio]). Each transponder is a header table (satellite,
  /// frequency + polarity, standard, modulation, symbol rate, FEC), then a
  /// stream summary (NID, TSID) and a channel table: name, country,
  /// category, package, encryption, SID, VPID, audio, PMT, PCR, TXT.
  static List<KosTransponder> parse(String html, {bool radio = false}) {
    final starts = [for (final m in _tpStart.allMatches(html)) m.start];
    final out = <KosTransponder>[];
    for (var k = 0; k < starts.length; k++) {
      final block = html.substring(starts[k], k + 1 < starts.length ? starts[k + 1] : html.length);
      final headEnd = block.indexOf('</table>');
      if (headEnd < 0) continue;
      final head = [for (final m in _cell.allMatches(block.substring(0, headEnd))) m[2]!];
      if (head.length < 9) continue;
      final f = _freq.firstMatch(_text(head[2]));
      if (f == null) continue;
      final pol = f[2]!;
      final ids = _nidTsid.firstMatch(_text(block));
      final channels = <KosChannel>[];
      final tableAt = block.indexOf('kos-channel-table');
      if (tableAt >= 0) {
        for (final row in _row.allMatches(block.substring(tableAt))) {
          final ch = _channel(row[1]!, radio);
          if (ch != null) channels.add(ch);
        }
      }
      out.add(KosTransponder(
        satellite: _text(head[1].split('<img').first),
        frequency: double.parse(f[1]!),
        polarity: pol == 'V' || pol == 'L' ? Polarity.vertical : Polarity.horizontal,
        symbolRate: _number(head[7]) ?? 0,
        standard: _text(head[5]),
        modulation: _text(head[6]),
        fec: _text(head[8]),
        networkId: int.tryParse(ids?[1] ?? ''),
        tsid: int.tryParse(ids?[2] ?? ''),
        channels: channels,
      ));
    }
    return out;
  }

  static KosChannel? _channel(String row, bool radio) {
    final cells = [for (final m in _cell.allMatches(row)) m[2]!];
    if (cells.length < 11) return null;
    final sid = _number(cells[6]);
    final name = _text(cells[1]);
    if (sid == null || name.isEmpty) return null;
    final vcell = cells[7];
    final vpid = _number(vcell);
    final enc = _text(cells[5].replaceAll(RegExp(r'<br\s*/?>'), '\n'));
    return KosChannel(
      name: name,
      sid: sid,
      vpid: radio ? null : vpid,
      // The TV page lists radio stations too (no video PID).
      radio: radio || vpid == null,
      video: vcell.contains('class="hevc"')
          ? VideoCodec.hevc
          : vcell.contains('class="mpeg4"')
              ? VideoCodec.h264
              : null,
      hd: vcell.contains('hd.gif'),
      audio: [
        for (final part in cells[8].split(RegExp(r'<br\s*/?>')))
          if (_audio(part) case final a?) a,
      ],
      pmt: _number(cells[9]),
      pcr: _number(cells[10]),
      teletext: cells.length > 11 ? _number(cells[11]) : null,
      encryption: enc.isEmpty || enc.toLowerCase() == 'clear'
          ? null
          : cells[5].split(RegExp(r'<br\s*/?>')).map(_text).where((s) => s.isNotEmpty).join(' / '),
      provider: _text(cells[4]),
      category: _text(cells[3]),
    );
  }

  static KosAudio? _audio(String html) {
    final pid = _number(html);
    if (pid == null) return null;
    final lower = html.toLowerCase();
    final text = _text(html).toLowerCase();
    final codec = lower.contains('e-ac3') || lower.contains('ddp') || lower.contains('dolby digital plus')
        ? AudioCodec.eac3
        : lower.contains('ac3') || lower.contains('/dd')
            ? AudioCodec.ac3
            : RegExp(r'\baac\b').hasMatch(text)
                ? AudioCodec.aac
                : AudioCodec.mpeg;
    final lang = RegExp(r'<font[^>]*>\s*([a-z]{3})\s*</font>').firstMatch(html);
    return KosAudio(pid, codec: codec, language: lang?[1]);
  }
}
