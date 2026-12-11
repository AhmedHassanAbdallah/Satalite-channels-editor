import 'dart:convert';
import 'dart:typed_data';
import '../../core/models/receiver_database.dart';

/// Original text of each parsed JSON object: unchanged objects are written
/// back exactly as they were (spacing, number spelling, unknown fields).
final Expando<String> _rawText = Expando<String>('chl raw text');

/// Supports Chmax (.chl) concatenated UTF-8 JSON channel lists.
class ChmaxChlParser
    implements
        ReceiverFormatPlugin,
        ChannelMergingFormat,
        ChannelCreatingFormat,
        ChannelDescribingFormat,
        SatelliteAddingFormat {
  @override
  String get formatId => 'chmax_chl_json';

  @override
  String get displayName => 'Chmax (.chl JSON)';

  @override
  int get maxNameChars => 64;

  @override
  int get maxSatelliteNameChars => 32;

  @override
  bool get satelliteNameAllowsArabic => true;

  @override
  bool canParse(Uint8List bytes) {
    if (bytes.length < 20) return false;
    // The first object is the index. Receivers write "Type" first; lists
    // saved by other editors can sort the keys ({"CHRadio":..,"Type":"index"}).
    final head = utf8.decode(bytes.sublist(0, bytes.length < 256 ? bytes.length : 256), allowMalformed: true);
    if (!head.startsWith('{"')) return false;
    final end = head.indexOf('}');
    return end > 0 && head.substring(0, end).contains('"Type":"index"');
  }

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final objects = _parseConcatenatedJson(text);

    final satellites = <Satellite>[];
    final transponders = <Transponder>[];
    final tvChannels = <Channel>[];
    final radioChannels = <Channel>[];
    final preservedMetaObjects = <Map<String, dynamic>>[];
    // The order of the object groups (receivers: index, fav, sat, tp, ch;
    // other editors put the favourites after the satellites).
    final sections = <String>[];
    // TV and radio objects in file order (some editors mix them).
    final kinds = StringBuffer();

    for (final obj in objects) {
      final type = obj['Type'];
      if (type is String && !sections.contains(type)) sections.add(type);
      if (type == 'index' || type == 'fav') {
        preservedMetaObjects.add(obj);
      } else if (type == 'sat') {
        // Angle: 0-3599 tenths, unsigned (3530 = 7.0° West).
        final angle = (obj['Angle'] as num?)?.toInt();
        satellites.add(
          Satellite(
            id: (obj['Index'] as num).toInt(),
            name: (obj['Name'] ?? '').toString(),
            rawBytes: Uint8List(0),
            extraJson: obj,
            orbitalPosition: angle == null || angle <= 0 || angle >= 3600
                ? null
                : (angle > 1800 ? -(3600 - angle) / 10 : angle / 10),
          ),
        );
      } else if (type == 'tp') {
        transponders.add(
          Transponder(
            id: (obj['Index'] as num).toInt(),
            satId: (obj['SatIndex'] as num).toInt(),
            frequencyMhz: (obj['Freq'] as num).toInt(),
            symbolRate: (obj['SR'] as num).toInt(),
            polarity: obj['Pol'] == 'V' ? Polarity.vertical : Polarity.horizontal,
            flags: 0,
            rawRecord: Uint8List(0),
            extraJson: obj,
          ),
        );
      } else if (type == 'ch') {
        final isRadio = obj['TVType'] != 'TV';
        final ch = Channel(
          originalIndex: (obj['Index'] as num).toInt(),
          name: (obj['Name'] ?? '').toString(),
          vpid: (obj['VideoPID'] as num?)?.toInt() ?? 0,
          pcrPid: (obj['PcrPID'] as num?)?.toInt() ?? 0,
          sid: (obj['SID'] as num?)?.toInt() ?? 0,
          pmtPid: (obj['PmtPID'] as num?)?.toInt() ?? 0,
          tpId: (obj['TPIndex'] as num?)?.toInt() ?? 0,
          isRadio: isRadio,
          rawRecord: Uint8List(0),
          extraJson: obj,
          scrambled: obj['CA'] is num ? obj['CA'] != 0 : null,
          hidden: obj['Hide'] is num ? obj['Hide'] != 0 : null,
        );
        kinds.write(isRadio ? 'R' : 'T');
        if (isRadio) {
          radioChannels.add(ch);
        } else {
          tvChannels.add(ch);
        }
      }
    }

    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: displayName,
      sourceFileName: fileName,
      rawFileHeader: Uint8List(0),
      satellites: satellites,
      transponders: transponders,
      tvChannels: tvChannels,
      radioChannels: radioChannels,
      rawTailSection: Uint8List(0),
      formatMeta: {
        'metaObjects': preservedMetaObjects,
        'sections': sections,
        'kinds': kinds.toString(),
        // Some files number channels with gaps or carry other counts in the
        // index object; an unchanged list keeps them as they are.
        'counts': [satellites.length, transponders.length, tvChannels.length, radioChannels.length],
        'tvOrder': [for (final c in tvChannels) c.originalIndex],
        'radioOrder': [for (final c in radioChannels) c.originalIndex],
      },
    );
  }

  static bool _sameOrder(List<Channel> list, Object? original) {
    if (original is! List<int> || original.length != list.length) return false;
    for (var i = 0; i < list.length; i++) {
      if (list[i].originalIndex != original[i]) return false;
    }
    return true;
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final buf = StringBuffer();
    final metaObjects = (db.formatMeta['metaObjects'] as List<Map<String, dynamic>>?) ?? [];

    final counts = [db.satellites.length, db.transponders.length, db.tvChannels.length, db.radioChannels.length];
    final original = db.formatMeta['counts'];
    final countsChanged = original is! List<int> || !_sameInts(original, counts);
    void writeMeta(String type) {
      for (final obj in metaObjects) {
        if (obj['Type'] != type) continue;
        _write(
            buf,
            obj,
            type == 'index' && countsChanged
                ? {'Sat': counts[0], 'TP': counts[1], 'ChTV': counts[2], 'CHRadio': counts[3]}
                : const {});
      }
    }

    void writeChannel(Channel ch, int? newIndex) {
      final obj = ch.extraJson ?? {};
      final hide =
          ch.hidden == null || (obj['Hide'] is num && (obj['Hide'] != 0) == ch.hidden) ? null : (ch.hidden! ? 1 : 0);
      _write(buf, obj, {if (newIndex != null) 'Index': newIndex, 'Name': ch.name, if (hide != null) 'Hide': hide});
    }

    void writeChannels() {
      final keepTv = _sameOrder(db.tvChannels, db.formatMeta['tvOrder']);
      final keepRadio = _sameOrder(db.radioChannels, db.formatMeta['radioOrder']);
      final kinds = db.formatMeta['kinds'];
      if (keepTv && keepRadio && kinds is String && kinds.length == db.tvChannels.length + db.radioChannels.length) {
        // Unchanged lists: the objects in their file order.
        var tv = 0, radio = 0;
        for (final k in kinds.codeUnits) {
          writeChannel(k == 0x52 ? db.radioChannels[radio++] : db.tvChannels[tv++], null);
        }
        return;
      }
      for (final (list, keep) in [(db.tvChannels, keepTv), (db.radioChannels, keepRadio)]) {
        for (int i = 0; i < list.length; i++) {
          writeChannel(list[i], keep ? null : i);
        }
      }
    }

    final sections = <String>[...?(db.formatMeta['sections'] as List?)?.cast<String>()];
    for (final type in const ['index', 'fav', 'sat', 'tp', 'ch']) {
      if (!sections.contains(type)) sections.add(type);
    }
    for (final type in sections) {
      switch (type) {
        case 'index' || 'fav':
          writeMeta(type);
        case 'sat':
          for (final s in db.satellites) {
            _write(buf, s.extraJson ?? {}, {'Name': s.name});
          }
        case 'tp':
          for (final t in db.transponders) {
            _write(buf, t.extraJson ?? {}, const {});
          }
        case 'ch':
          writeChannels();
      }
    }

    return Uint8List.fromList(utf8.encode(buf.toString()));
  }

  static bool _sameInts(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  String? mergeBlocker(ReceiverDatabase target, ReceiverDatabase source) =>
      source.formatId == formatId ? null : 'الملف التاني مش من نفس النوع';

  /// A copy of the source object with TPIndex set to [tp]'s index.
  @override
  Channel adoptChannel(ReceiverDatabase target, ReceiverDatabase source, Channel ch, Transponder tp) {
    final obj = <String, dynamic>{...?ch.extraJson, 'TPIndex': tp.id};
    return Channel(
      originalIndex: -1,
      name: ch.name,
      vpid: ch.vpid,
      pcrPid: ch.pcrPid,
      sid: ch.sid,
      pmtPid: ch.pmtPid,
      tpId: tp.id,
      isRadio: ch.isRadio,
      rawRecord: Uint8List(0),
      extraJson: obj,
      scrambled: ch.scrambled,
      hidden: ch.hidden,
    );
  }

  /// The channel's audio tracks, video type, teletext PID and provider.
  @override
  NewChannelSpec describeChannel(ReceiverDatabase db, Channel ch) {
    final o = ch.extraJson ?? const <String, dynamic>{};
    final audio = <NewAudioTrack>[
      for (final a in (o['Audio'] is List ? o['Audio'] as List : const []))
        if (a is Map && a['PID'] is num && a['PID'] != 0 && a['PID'] != 8191)
          NewAudioTrack(
            (a['PID'] as num).toInt(),
            codec: switch ('${a['Type']}'.toUpperCase()) {
              'AAC' || 'HEAAC' => AudioCodec.aac,
              'AC3P' || 'EAC3' => AudioCodec.eac3,
              'AC3' => AudioCodec.ac3,
              _ => a['DolbyAC3'] == 1 ? AudioCodec.ac3 : AudioCodec.mpeg,
            },
            language: a['Lang'] is String && a['Lang'] != 'Undef' ? a['Lang'] as String : null,
          ),
    ];
    final base = basicChannelSpec(ch, audio: audio);
    final ttx = o['TTXPID'];
    return NewChannelSpec(
      name: base.name,
      isRadio: base.isRadio,
      sid: base.sid,
      vpid: base.vpid,
      video: switch ('${o['VideoType']}'.toUpperCase()) {
        'H264' => VideoCodec.h264,
        'H265' || 'HEVC' => VideoCodec.hevc,
        'MPEG-2' || 'MPEG2' => VideoCodec.mpeg2,
        _ => null,
      },
      audio: audio,
      pcrPid: base.pcrPid,
      pmtPid: base.pmtPid,
      teletextPid: ttx is num && ttx > 0 && ttx < 8191 ? ttx.toInt() : null,
      scrambled: base.scrambled,
      provider: o['Provider'] is String ? o['Provider'] as String : '',
    );
  }

  /// A copy of one of the file's "ch" objects of the same kind (the same
  /// encryption when there is one) with the transponder, SID, name, PIDs,
  /// codecs and audio tracks of [spec]; the other fields keep the file's
  /// spelling.
  @override
  Channel? createChannel(ReceiverDatabase db, NewChannelSpec spec, Transponder tp) {
    final all = (spec.isRadio ? db.radioChannels : db.tvChannels).where((c) => c.extraJson != null).toList();
    if (all.isEmpty || !db.transponders.contains(tp)) return null;
    final same = all.where((c) => (c.scrambled ?? false) == spec.scrambled).toList();
    final t = (same.isEmpty ? all : same).first.extraJson!;
    final obj = <String, dynamic>{...t};
    void set(String k, Object v) {
      if (t.containsKey(k)) obj[k] = v;
    }

    final vpid = spec.isRadio ? 8191 : (spec.vpid ?? 8191);
    set('TPIndex', tp.id);
    set('SID', spec.sid);
    set('Name', spec.name);
    set('VideoPID', vpid);
    set('PcrPID', spec.pcrPid ?? vpid);
    set('PmtPID', spec.pmtPid ?? 0);
    set('TTXPID', spec.teletextPid ?? 8191);
    final ca = t['CA'] is num && t['CA'] != 0 ? t['CA'] as num : 1;
    set('CA', spec.scrambled ? ca : 0);
    for (final k in const ['Lock', 'Skip', 'Hide']) {
      set(k, 0);
    }
    if (!spec.isRadio && spec.vpid != null) {
      set(
          'VideoType',
          switch (spec.video) {
            VideoCodec.h264 => 'H264',
            VideoCodec.hevc => 'H265',
            _ => 'MPEG-2',
          });
    }
    set('Provider', spec.provider);
    final audioTemplate = t['Audio'] is List && (t['Audio'] as List).isNotEmpty && (t['Audio'] as List).first is Map
        ? Map<String, dynamic>.from((t['Audio'] as List).first as Map)
        : <String, dynamic>{'PID': 0, 'Type': 'MPEG-1', 'Lang': 'Undef', 'DolbyAC3': 0};
    set('Audio', [
      for (final a in spec.audio)
        {
          ...audioTemplate,
          'PID': a.pid,
          'Type': switch (a.codec) {
            AudioCodec.aac => 'AAC',
            AudioCodec.ac3 => 'AC3',
            AudioCodec.eac3 => 'AC3P',
            AudioCodec.mpeg => 'MPEG-1',
          },
          if (audioTemplate.containsKey('Lang')) 'Lang': a.language ?? 'Undef',
          if (audioTemplate.containsKey('DolbyAC3'))
            'DolbyAC3': a.codec == AudioCodec.ac3 || a.codec == AudioCodec.eac3 ? 1 : 0,
        },
    ]);
    set('Sub', const <Object>[]);
    return Channel(
      originalIndex: -1,
      name: spec.name,
      vpid: vpid,
      pcrPid: spec.pcrPid ?? vpid,
      sid: spec.sid,
      pmtPid: spec.pmtPid ?? 0,
      tpId: tp.id,
      isRadio: spec.isRadio,
      rawRecord: Uint8List(0),
      extraJson: obj,
      scrambled: spec.scrambled,
      hidden: obj['Hide'] is num ? false : null,
    );
  }

  /// New "tp" object: a copy of one of the satellite's transponders (FEC and
  /// other fields kept) with the next free Index.
  @override
  Transponder addTransponder(ReceiverDatabase db, int satId, int frequencyMhz, int symbolRate, Polarity polarity) {
    if (db.transponders.isEmpty) throw StateError('no template transponder');
    final template = db.transponders.lastWhere((t) => t.satId == satId, orElse: () => db.transponders.last);
    var maxIndex = -1;
    for (final t in db.transponders) {
      if (t.id > maxIndex) maxIndex = t.id;
    }
    final pol = polarity == Polarity.vertical ? 'V' : 'H';
    final obj = <String, dynamic>{
      ...?template.extraJson,
      'Index': maxIndex + 1,
      'SatIndex': satId,
      'Freq': frequencyMhz,
      'SR': symbolRate,
      'Pol': pol,
    };
    final tp = Transponder(
      id: maxIndex + 1,
      satId: satId,
      frequencyMhz: frequencyMhz,
      symbolRate: symbolRate,
      polarity: polarity,
      flags: 0,
      rawRecord: Uint8List(0),
      extraJson: obj,
    );
    db.transponders.add(tp);
    return tp;
  }

  /// New "sat" object: a copy of the last one (Band and other fields kept)
  /// with the next free Index, the name and Angle (0-3599 tenths, West as
  /// 3600 - tenths).
  @override
  Satellite? addSatellite(ReceiverDatabase db, String name, double position) {
    final tenths = (position.abs() * 10).round();
    if (db.satellites.isEmpty || tenths == 0 || tenths > 1800) return null;
    var maxIndex = -1;
    for (final s in db.satellites) {
      if (s.id > maxIndex) maxIndex = s.id;
    }
    final angle = position < 0 ? 3600 - tenths : tenths;
    final obj = <String, dynamic>{
      ...?db.satellites.last.extraJson,
      'Index': maxIndex + 1,
      'Name': name.trim(),
      'Angle': angle,
    };
    final sat = Satellite(
      id: maxIndex + 1,
      name: name.trim(),
      rawBytes: Uint8List(0),
      extraJson: obj,
      orbitalPosition: position < 0 ? -tenths / 10 : tenths / 10,
    );
    db.satellites.add(sat);
    return sat;
  }

  /// Writes [obj] with [changes]: its original text when nothing changed,
  /// otherwise compact JSON with the fields in their original order.
  void _write(StringBuffer buf, Map<String, dynamic> obj, Map<String, Object> changes) {
    final raw = _rawText[obj];
    final changed = changes.entries.any((e) => obj[e.key] != e.value);
    if (raw != null && !changed) {
      buf.write(raw);
      return;
    }
    buf.write(jsonEncode({...obj, ...changes}));
  }

  List<Map<String, dynamic>> _parseConcatenatedJson(String input) {
    final result = <Map<String, dynamic>>[];
    int depth = 0;
    bool inString = false;
    bool escaped = false;
    int start = -1;

    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == '\\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        if (depth == 0) start = i;
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0 && start != -1) {
          final raw = input.substring(start, i + 1);
          final obj = jsonDecode(raw) as Map<String, dynamic>;
          _rawText[obj] = raw;
          result.add(obj);
          start = -1;
        }
      }
    }
    return result;
  }
}
