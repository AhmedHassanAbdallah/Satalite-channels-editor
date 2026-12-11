import 'dart:typed_data';

import '../../core/codecs/arabic_codecs.dart';
import '../../core/codecs/dvb_text.dart';
import '../../core/codecs/text_field.dart';
import '../../core/models/receiver_database.dart';

/// Record layout of one db15 firmware build (sizes are not stored in the file).
class Db15Layout {
  final int satSz;
  final int tpSz;
  final int chSz;
  final bool combo;

  /// Bytes between the 24-byte header and the satellite table (Combo
  /// 16M builds with 36-byte transponders keep 4 there).
  final int satGap;

  /// Combo builds that mix 112-byte Combo records with 92-byte standard ones
  /// (each record says which it is by where its kind byte sits).
  final bool mixed;

  /// Size of the radio records when it differs from the TV ones (BlueMenu V2
  /// and Royal 1NET-64: TV 88, radio 92); 0 = same as [chSz].
  final int radioChSz;

  /// Seen in the analysed reference files (others are a last-resort guess).
  final bool known;

  const Db15Layout(
    this.satSz,
    this.tpSz,
    this.chSz, {
    this.combo = false,
    this.satGap = 0,
    this.mixed = false,
    this.radioChSz = 0,
    this.known = true,
  });

  /// Record size of a TV or radio channel.
  int chSizeFor({required bool radio}) => radio && radioChSz > 0 ? radioChSz : chSz;

  /// Layout of the 92-byte standard records inside a [mixed] file.
  Db15Layout get standardRecord => Db15Layout(satSz, tpSz, 92, satGap: satGap);

  /// Transponder fields start after an optional 16-byte name.
  int get tpCore => combo ? tpSz - 36 : (tpSz >= 32 ? 16 : (tpSz == 20 ? 4 : 0));
  int get tpFreq => tpCore + (combo ? 4 : 0);
  int get tpSr => tpCore + (combo ? 8 : 2);
  int get tpSat => tpCore + (combo ? 10 : 4);
  int get tpPol => tpCore + (combo ? 3 : 8);

  /// Channel: standard = [flag][kind][42-byte name][body];
  /// combo = [40/80-byte name][flag][kind][u16 number][body].
  int get chBody => combo && chSz >= 148 ? 84 : 44;
  int get chNameOff => combo ? 0 : 2;
  int get chNameLen => combo ? chBody - 4 : 42;
  int get chKindOff => (combo ? chNameLen : 0) + 1;

  /// Longest name in bytes (marker included): 39 characters after the marker
  /// like the receiver menu, and room for a terminator in short fields.
  int get maxNameBytes => chNameLen - 2 < 40 ? chNameLen - 2 : 40;

  /// The "Daki" builds whose edits were confirmed byte for byte against
  /// another editor; they mark user-edited names with body+10 bit 0x20.
  bool get confirmed => !combo && satSz == 36 && tpSz == 36 && (chSz == 92 || chSz == 104);

  @override
  String toString() =>
      '${combo ? 'Combo ' : ''}$satSz${satGap > 0 ? '+$satGap' : ''}/$tpSz/$chSz${mixed ? '+92' : ''}${radioChSz > 0 ? '/r$radioChSz' : ''}';
}

/// Sunplus "db15" (.bin) channel databases: Daqi/Dakki, Vanilla HSP V1–V3,
/// Multistream 1–3, NET-1TN-LED, BlueMenu, Royal / Star Net, 90% 702, and the
/// Combo 4M / 8M / 16M / 2517 builds.
///
/// Field map from the analysis of 124 reference files (git history:
/// docs/formats/sunplus-db15.md). Only the record sizes seen in those files
/// are accepted first, and the content must confirm the layout (≥ 97 % of
/// transponders and channels plausible).
class SunplusDb15sParser
    implements
        ReceiverFormatPlugin,
        FavoriteGroupsFormat,
        ChannelMergingFormat,
        ChannelCreatingFormat,
        ChannelDescribingFormat,
        SatelliteAddingFormat {
  static const int _headerSize = 24;
  static const double _minScore = 0.97;

  static final List<Db15Layout> knownLayouts = [
    for (final s in [36, 32])
      for (final t in [36, 32, 20, 16])
        for (final c in [92, 88, 96, 100, 104, 120]) Db15Layout(s, t, c),
    const Db15Layout(32, 52, 108, combo: true), // Combo 4M
    const Db15Layout(32, 52, 112, combo: true), // Combo 8M
    const Db15Layout(32, 52, 116, combo: true), // Combo 8M (newer)
    const Db15Layout(32, 36, 112, combo: true), // Combo 16M Multistream
    const Db15Layout(32, 36, 112, combo: true, satGap: 4), // Combo 16M (4 bytes before the satellites)
    const Db15Layout(36, 52, 148, combo: true), // Combo2517
    const Db15Layout(36, 16, 88, radioChSz: 92), // BlueMenu V2 (Omega Classic, Power Star)
    const Db15Layout(32, 32, 88, radioChSz: 92), // Royal 999 / Star Net X5 (1NET-1TN-LED1-64)
  ];

  /// Combo builds whose channel table mixes 112-byte and 92-byte records.
  static const Db15Layout mixedCombo = Db15Layout(32, 52, 112, combo: true, mixed: true);

  @override
  List<String> get favoriteGroupNames => const ['أخبار', 'علوم', 'رياضة', 'أفلام', 'أطفال', 'موسيقى', 'موضة', 'اقتصاد'];

  @override
  String get formatId => 'sunplus_db15s';

  @override
  String get displayName => 'Sunplus db15 (.bin)';

  /// 39 characters in most builds; Combo 108/112 fields hold 37.
  @override
  int get maxNameChars => 37;

  /// Satellite name: 16 bytes at +4 (Latin as is, Arabic 0x02 + ISO-8859-6).
  static const int _satNameStart = 4;
  static const int _satNameField = 16;

  @override
  int get maxSatelliteNameChars => _satNameField - 1;

  @override
  bool get satelliteNameAllowsArabic => true;

  @override
  bool canParse(Uint8List bytes) {
    if (bytes.length < 128) return false;
    return bytes[0] == 0x64 && bytes[1] == 0x62 && bytes[2] == 0x31 && bytes[3] == 0x35; // "db15"
  }

  static int _u16(Uint8List b, int o) => b[o] | (b[o + 1] << 8);

  /// Fraction of transponders (plausible frequency, valid satellite) and
  /// channels (TV/radio kind byte, valid transponder) that fit [l].
  static double _score(Uint8List d, Db15Layout l, int sats, int tps, int tv, int radio) {
    var ok = 0, n = 0;
    final tp0 = _headerSize + l.satGap + l.satSz * sats;
    for (var i = 0; i < tps; i++) {
      final o = tp0 + l.tpSz * i;
      final f = _u16(d, o + l.tpFreq);
      n++;
      final freqOk = (f >= 10000 && f <= 13000) || (f >= 3000 && f <= 4300);
      if (freqOk && _u16(d, o + l.tpSat) < (sats > 0 ? sats : 1)) ok++;
    }
    final ch0 = tp0 + l.tpSz * tps;
    for (var k = 0; k < tv + radio; k++) {
      final o = ch0 + (k < tv ? l.chSz * k : l.chSz * tv + l.chSizeFor(radio: true) * (k - tv));
      n++;
      if (d[o + l.chKindOff] == (k < tv ? 1 : 2) && _u16(d, o + l.chBody) < (tps > 0 ? tps : 1)) ok++;
    }
    return n == 0 ? 0 : ok / n;
  }

  /// Layout and tail size; throws when no layout is confirmed by the content.
  static (Db15Layout, int) detectLayout(Uint8List d, int sats, int tps, int tv, int radio) {
    final total = tv + radio;
    Db15Layout? bestLayout;
    var bestTail = 0;
    var bestScore = -1.0;
    var ambiguous = false;

    void consider(Db15Layout l, int tail) {
      final size = _headerSize +
          l.satGap +
          l.satSz * sats +
          l.tpSz * tps +
          l.chSz * tv +
          l.chSizeFor(radio: true) * radio +
          tail;
      if (size != d.length) return;
      final s = _score(d, l, sats, tps, tv, radio);
      if (s < _minScore) return;
      if (s > bestScore) {
        bestLayout = l;
        bestTail = tail;
        bestScore = s;
        ambiguous = false;
      } else if (s == bestScore) {
        ambiguous = true;
      }
    }

    const tails = [0, 2, 4, 532, 568];
    for (final tail in tails) {
      for (final l in knownLayouts) {
        consider(l, tail);
      }
      if (bestLayout != null) break;
    }
    if (bestLayout == null && mixedRecordSizes(d, mixedCombo, sats, tps, tv, radio) != null) {
      if (_score(d, mixedCombo, sats, tps, 0, 0) >= _minScore) bestLayout = mixedCombo;
    }
    if (bestLayout == null) {
      // Unknown build: standard field map with any plausible record sizes.
      for (final tail in tails) {
        for (final s in [32, 36, 40, 44, 48, 52]) {
          for (final t in [16, 20, 24, 28, 32, 36, 40, 44, 48]) {
            for (var c = 80; c <= 160; c += 4) {
              consider(Db15Layout(s, t, c, known: false), tail);
            }
          }
        }
        if (bestLayout != null) break;
      }
    }
    final l = bestLayout;
    if (l == null) {
      throw FormatException(
        'نوع ملف Sunplus ده لسه مش متحلّل ($sats قمر، $tps تردد، $total قناة، ${d.length} بايت). ابعته علشان نضيفه.',
      );
    }
    if (ambiguous) {
      throw FormatException('مش قادرين نحدد شكل سجلات الملف ده بدقة ($l).');
    }
    return (l, bestTail);
  }

  /// Record sizes of a [Db15Layout.mixed] channel table, or null when a
  /// record is unclear or the records do not end exactly at the file end.
  static List<int>? mixedRecordSizes(Uint8List d, Db15Layout l, int sats, int tps, int tv, int radio) {
    var p = _headerSize + l.satGap + l.satSz * sats + l.tpSz * tps;
    final sizes = <int>[];
    var combo = 0;
    for (var k = 0; k < tv + radio; k++) {
      final kind = k < tv ? 1 : 2;
      if (p + 92 > d.length) return null;
      final asCombo = p + l.chSz <= d.length && d[p + 41] == kind && _u16(d, p + 44) < tps;
      final asStandard = d[p + 1] == kind && _u16(d, p + 44) < tps;
      if (asCombo == asStandard) return null;
      final size = asCombo ? l.chSz : 92;
      if (asCombo) combo++;
      sizes.add(size);
      p += size;
    }
    if (p != d.length || combo == 0 || combo == sizes.length) return null;
    return sizes;
  }

  /// Field map of one channel record ([Db15Layout.mixed] files hold both kinds).
  static Db15Layout recordLayout(Channel ch, Db15Layout l) =>
      l.mixed && ch.rawRecord.length != l.chSz ? l.standardRecord : l;

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final bd = ByteData.sublistView(bytes);
    final tpCount = bd.getUint32(8, Endian.little);
    final tvCount = bd.getUint32(12, Endian.little);
    final radioCount = bd.getUint32(16, Endian.little);
    final satCount = bd.getUint32(20, Endian.little);
    if (tpCount > 20000 || tvCount > 50000 || radioCount > 50000 || satCount > 1000) {
      throw const FormatException('أرقام الهيدر في ملف Sunplus مش منطقية.');
    }
    final (l, tailSz) = detectLayout(bytes, satCount, tpCount, tvCount, radioCount);
    final sizes = l.mixed ? mixedRecordSizes(bytes, l, satCount, tpCount, tvCount, radioCount)! : null;
    var offset = _headerSize + l.satGap;

    final satellites = <Satellite>[];
    for (var i = 0; i < satCount; i++) {
      final raw = Uint8List.fromList(bytes.sublist(offset, offset + l.satSz));
      satellites.add(Satellite(id: i, name: _satName(raw), rawBytes: raw, orbitalPosition: _orbitalPosition(raw)));
      offset += l.satSz;
    }

    final transponders = <Transponder>[];
    for (var i = 0; i < tpCount; i++) {
      final raw = Uint8List.fromList(bytes.sublist(offset, offset + l.tpSz));
      final satIdx = _u16(raw, l.tpSat);
      final pol = raw[l.tpPol];
      transponders.add(Transponder(
        id: i,
        satId: satIdx < satCount ? satIdx : -1,
        frequencyMhz: _u16(raw, l.tpFreq),
        symbolRate: _u16(raw, l.tpSr),
        polarity: pol == 1 ? Polarity.horizontal : Polarity.vertical,
        flags: pol,
        rawRecord: raw,
      ));
      offset += l.tpSz;
    }

    final tvChannels = <Channel>[];
    final radioChannels = <Channel>[];
    final arabicStyle = _ArabicStyle();
    for (var i = 0; i < tvCount + radioCount; i++) {
      final size = sizes?[i] ?? l.chSizeFor(radio: i >= tvCount);
      final raw = Uint8List.fromList(bytes.sublist(offset, offset + size));
      final rl = size == l.chSz ? l : l.standardRecord;
      final body = rl.chBody;
      final nameBytes = DvbText.fieldBytes(raw, rl.chNameOff, rl.chNameLen);
      arabicStyle.add(nameBytes);
      final isRadio = i >= tvCount;
      final ch = Channel(
        originalIndex: i,
        name: DvbText.decode(nameBytes).trimRight(),
        tpId: _u16(raw, body),
        sid: _u16(raw, body + 2),
        vpid: _u16(raw, body + 12),
        pcrPid: _u16(raw, body + 36),
        pmtPid: _u16(raw, body + 38),
        isRadio: isRadio,
        rawRecord: raw,
        originalNamePrefix: nameBytes.isEmpty ? 0 : nameBytes[0],
        favoriteMask: raw[body + 8],
        scrambled: raw[body + 9] & 0x10 != 0,
      );
      (isRadio ? radioChannels : tvChannels).add(ch);
      offset += size;
    }

    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: 'Sunplus db15 ($l${l.known ? '' : '، غير مؤكد'})',
      sourceFileName: fileName,
      rawFileHeader: Uint8List.fromList(bytes.sublist(0, _headerSize + l.satGap)),
      satellites: satellites,
      transponders: transponders,
      tvChannels: tvChannels,
      radioChannels: radioChannels,
      rawTailSection: Uint8List.fromList(bytes.sublist(offset)),
      formatMeta: {
        'layout': l,
        'satSz': l.satSz,
        'tpSz': l.tpSz,
        'chSz': l.chSz,
        'tailSz': tailSz,
        'arabicUtf8': arabicStyle.utf8,
        'utf8Marker': arabicStyle.utf8Marker,
      },
    );
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final l = db.formatMeta['layout'] as Db15Layout;
    final out = BytesBuilder(copy: false);
    final hdr = Uint8List.fromList(db.rawFileHeader);
    final hbd = ByteData.sublistView(hdr);
    hbd.setUint32(8, db.transponders.length, Endian.little);
    hbd.setUint32(12, db.tvChannels.length, Endian.little);
    hbd.setUint32(16, db.radioChannels.length, Endian.little);
    hbd.setUint32(20, db.satellites.length, Endian.little);
    out.add(hdr);

    final style = _ArabicStyle.of(db);
    for (final s in db.satellites) {
      out.add(_patchSatName(s, style));
    }
    for (final t in db.transponders) {
      out.add(t.rawRecord);
    }
    for (final ch in [...db.tvChannels, ...db.radioChannels]) {
      out.add(_patchFavorites(_patchChannelName(ch, recordLayout(ch, l), style), ch, recordLayout(ch, l)));
    }
    out.add(db.rawTailSection);
    return out.toBytes();
  }

  /// Original record when the name is unchanged; otherwise only the old and
  /// new name bytes are rewritten (some builds keep a channel number right
  /// after a short name, which must survive).
  Uint8List _patchChannelName(Channel ch, Db15Layout l, _ArabicStyle style) {
    final rec = ch.rawRecord;
    final old = DvbText.fieldBytes(rec, l.chNameOff, l.chNameLen);
    if (ch.name == DvbText.decode(old).trimRight()) return rec;
    final out = Uint8List.fromList(rec);
    final enc = DvbText.cut(
      DvbText.encode(
        ch.name,
        originalMarker: old.isEmpty ? null : old[0],
        utf8Arabic: style.utf8,
        utf8Marker: style.utf8Marker,
      ),
      l.maxNameBytes,
    );
    final clear = old.length > enc.length ? old.length : enc.length;
    for (var i = 0; i < clear && i < l.chNameLen; i++) {
      out[l.chNameOff + i] = 0;
    }
    out.setRange(l.chNameOff, l.chNameOff + enc.length, enc);
    if (l.confirmed) out[l.chBody + 10] |= 0x20; // "name edited by the user"
    return out;
  }

  /// New transponder: a copy of one of the satellite's transponders (any one
  /// when it has none) with frequency, symbol rate, polarity, satellite and a
  /// new id written at the verified offsets, and its name field cleared.
  /// Appended at the end, so channel references stay valid.
  @override
  Transponder addTransponder(ReceiverDatabase db, int satId, int frequencyMhz, int symbolRate, Polarity polarity) {
    final l = db.formatMeta['layout'] as Db15Layout;
    if (db.transponders.isEmpty) throw StateError('no template transponder');
    final template = db.transponders.lastWhere((t) => t.satId == satId, orElse: () => db.transponders.last);
    final rec = Uint8List.fromList(template.rawRecord);
    final bd = ByteData.sublistView(rec);
    final idOff = l.combo ? l.tpCore : l.tpCore + 6;
    var maxId = 0;
    for (final t in db.transponders) {
      final v = _u16(t.rawRecord, idOff);
      if (v > maxId) maxId = v;
    }
    if (l.tpCore >= 16) rec.fillRange(l.tpCore - 16, l.tpCore, 0); // 16-byte name before the fields
    bd.setUint16(l.tpFreq, frequencyMhz, Endian.little);
    bd.setUint16(l.tpSr, symbolRate, Endian.little);
    bd.setUint16(l.tpSat, satId < 0 ? 0 : satId, Endian.little);
    bd.setUint16(idOff, (maxId + 1) & 0xFFFF, Endian.little);
    rec[l.tpPol] = polarity == Polarity.horizontal ? 1 : 0;
    final tp = Transponder(
      id: db.transponders.length,
      satId: satId,
      frequencyMhz: frequencyMhz,
      symbolRate: symbolRate,
      polarity: polarity,
      flags: rec[l.tpPol],
      rawRecord: rec,
    );
    db.transponders.add(tp);
    return tp;
  }

  /// New satellite: a copy of the last satellite whose position is known
  /// (its LNB/DiSEqC bytes too, to be checked on the receiver), with the name
  /// at +4 and the position at S-12 (tenths, West flag 0x10 in byte 0) — the
  /// fields read for grouping. Only standard 36-byte records carry the
  /// position, so other layouts get no satellite. Appended at the end, so
  /// the transponders' satellite indexes stay valid.
  @override
  Satellite? addSatellite(ReceiverDatabase db, String name, double position) {
    final l = db.formatMeta['layout'] as Db15Layout;
    final tenths = (position.abs() * 10).round();
    if (l.combo || l.satSz != 36 || tenths == 0 || tenths > 1800) return null;
    final template = db.satellites.lastWhere((s) => s.orbitalPosition != null && s.rawBytes.length == 36,
        orElse: () => Satellite(id: -1, name: '', rawBytes: Uint8List(0)));
    if (template.id < 0) return null;
    final rec = Uint8List.fromList(template.rawBytes);
    ByteData.sublistView(rec).setUint16(rec.length - 12, tenths, Endian.little);
    rec[0] = position < 0 ? rec[0] | 0x10 : rec[0] & ~0x10;
    final sat =
        Satellite(id: db.satellites.length, name: name.trim(), rawBytes: rec, orbitalPosition: _orbitalPosition(rec));
    if (sat.name == _satName(rec)) return null; // same name as the template: not a new satellite
    db.satellites.add(sat);
    return sat;
  }

  /// Channels are copied whole, so both files need the same record sizes.
  @override
  String? mergeBlocker(ReceiverDatabase target, ReceiverDatabase source) {
    if (source.formatId != formatId) return 'الملف التاني مش من نفس النوع';
    final a = target.formatMeta['layout'] as Db15Layout, b = source.formatMeta['layout'] as Db15Layout;
    if (a.mixed || b.mixed) return 'ملفات الكومبو المختلطة مش بتتدمج';
    final same = a.satSz == b.satSz &&
        a.tpSz == b.tpSz &&
        a.chSz == b.chSz &&
        a.combo == b.combo &&
        a.chSizeFor(radio: true) == b.chSizeFor(radio: true);
    return same ? null : 'الملفين لأجهزة مختلفة (حجم السجلات مختلف: $a و $b)';
  }

  /// The source record with its transponder index (body + 0) pointing at
  /// [tp]. When the two files write Arabic differently, the name bytes are
  /// cleared so export writes the name the way the target file does.
  @override
  Channel adoptChannel(ReceiverDatabase target, ReceiverDatabase source, Channel ch, Transponder tp) {
    final l = recordLayout(ch, target.formatMeta['layout'] as Db15Layout);
    final rec = Uint8List.fromList(ch.rawRecord);
    ByteData.sublistView(rec).setUint16(l.chBody, target.transponders.indexOf(tp), Endian.little);
    final restyle = target.formatMeta['arabicUtf8'] != source.formatMeta['arabicUtf8'] ||
        target.formatMeta['utf8Marker'] != source.formatMeta['utf8Marker'];
    if (restyle && RegExp('[؀-ۿ]').hasMatch(ch.name)) {
      rec.fillRange(l.chNameOff, l.chNameOff + l.chNameLen, 0);
    }
    return Channel(
      originalIndex: -1,
      name: ch.name,
      tpId: target.transponders.indexOf(tp),
      sid: ch.sid,
      vpid: ch.vpid,
      pcrPid: ch.pcrPid,
      pmtPid: ch.pmtPid,
      isRadio: ch.isRadio,
      rawRecord: rec,
      originalNamePrefix: ch.originalNamePrefix,
      favoriteMask: ch.favoriteMask,
      scrambled: ch.scrambled,
    );
  }

  // Channel body fields beyond the ones parse() reads, matched against
  // KingOfSat on the ready files (every layout, ~490 channels each): TSID
  // +4, original network id +6, video stream type +16 (0x02 MPEG-2, 0x1B
  // H.264), audio PID +20 and its stream type +24 (0x03/0x04 MPEG, 0x0F AAC,
  // 0x81 AC3), second audio PID +28 and type +32 (0 = none).
  static const _bodyVariable = {
    0,
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    12,
    13,
    16,
    20,
    21,
    24,
    28,
    29,
    32,
    36,
    37,
    38,
    39,
    40,
    41
  };

  /// The channel's PIDs and stream types at the verified body offsets
  /// (video +12/+16, audio +20/+24 and +28/+32, PCR +36, PMT +38, TSID +4,
  /// network id +6); the top 3 bits of a PID field are not part of the PID.
  @override
  NewChannelSpec describeChannel(ReceiverDatabase db, Channel ch) {
    final l = db.formatMeta['layout'];
    final r = ch.rawRecord;
    if (l is! Db15Layout || r.isEmpty) return basicChannelSpec(ch);
    final b = recordLayout(ch, l).chBody;
    if (r.length < b + 40) return basicChannelSpec(ch);
    int pid(int off) => _u16(r, b + off) & 0x1FFF;
    AudioCodec codec(int t) => switch (t) {
          0x0F || 0x11 => AudioCodec.aac,
          0x81 || 0x6A => AudioCodec.ac3,
          0x87 || 0x7A => AudioCodec.eac3,
          _ => AudioCodec.mpeg,
        };
    final audio = <NewAudioTrack>[
      if (pid(20) != 0 && pid(20) != 0x1FFF) NewAudioTrack(pid(20), codec: codec(r[b + 24])),
      if (r[b + 32] != 0 && pid(28) != 0 && pid(28) != 0x1FFF) NewAudioTrack(pid(28), codec: codec(r[b + 32])),
    ];
    final base = basicChannelSpec(ch, audio: audio);
    return NewChannelSpec(
      name: base.name,
      isRadio: base.isRadio,
      sid: base.sid,
      vpid: base.vpid,
      video: switch (r[b + 16]) {
        0x1B => VideoCodec.h264,
        0x24 => VideoCodec.hevc,
        0x01 || 0x02 => VideoCodec.mpeg2,
        _ => null,
      },
      audio: audio,
      pcrPid: base.pcrPid,
      pmtPid: base.pmtPid,
      scrambled: base.scrambled,
      tsid: _u16(r, b + 4),
      networkId: _u16(r, b + 6),
    );
  }

  static int _videoType(VideoCodec? v) => switch (v) {
        VideoCodec.h264 => 0x1B,
        VideoCodec.hevc => 0x24,
        _ => 0x02,
      };

  static int _audioType(AudioCodec c) => switch (c) {
        AudioCodec.aac => 0x0F,
        AudioCodec.ac3 => 0x81,
        AudioCodec.eac3 => 0x87,
        AudioCodec.mpeg => 0x03,
      };

  /// A copy of the file's most typical channel of the same kind (same
  /// encryption and number of audio tracks when there is one), with the
  /// transponder, SID, stream ids, PIDs and stream types written at the
  /// verified offsets, favourites cleared and the old name removed (export
  /// writes the new one). Every other byte stays as the receiver wrote it.
  @override
  Channel? createChannel(ReceiverDatabase db, NewChannelSpec spec, Transponder tp) {
    final l = db.formatMeta['layout'] as Db15Layout;
    final tpIndex = db.transponders.indexOf(tp);
    if (tpIndex < 0 || !l.known) return null;
    final template = _creationTemplate(db, l, spec, tpIndex);
    if (template == null) return null;
    final tl = recordLayout(template, l);
    final b = tl.chBody;
    final rec = Uint8List.fromList(template.rawRecord);
    final bd = ByteData.sublistView(rec);
    void put(int off, int v) => bd.setUint16(b + off, v & 0xFFFF, Endian.little);

    final ids = _streamIds(db, l, tpIndex) ?? (spec.tsid ?? 0, spec.networkId ?? 0);
    put(0, tpIndex);
    put(2, spec.sid);
    put(4, ids.$1);
    put(6, ids.$2);
    rec[b + 8] = 0;
    rec[b + 9] = (rec[b + 9] & ~0x10) | (spec.scrambled ? 0x10 : 0);
    final audio = spec.audio;
    if (!spec.isRadio) {
      put(12, spec.vpid ?? 0x1FFF);
      rec[b + 16] = spec.vpid == null ? 0 : _videoType(spec.video);
    }
    put(20, audio.isEmpty ? 0x1FFF : audio[0].pid);
    rec[b + 24] = audio.isEmpty ? 0 : _audioType(audio[0].codec);
    if (audio.length > 1) {
      put(28, audio[1].pid);
      rec[b + 32] = _audioType(audio[1].codec);
    } else if (rec[b + 32] != 0) {
      put(28, 0);
      rec[b + 32] = 0;
    }
    final pcr = spec.pcrPid ?? spec.vpid ?? (audio.isEmpty ? 0x1FFF : audio[0].pid);
    put(36, pcr);
    put(38, spec.pmtPid ?? 0);
    final oldName = DvbText.fieldBytes(rec, tl.chNameOff, tl.chNameLen);
    rec.fillRange(tl.chNameOff, tl.chNameOff + oldName.length, 0);

    return Channel(
      originalIndex: -1,
      name: spec.name,
      tpId: tpIndex,
      sid: spec.sid,
      vpid: _u16(rec, b + 12),
      pcrPid: pcr,
      pmtPid: spec.pmtPid ?? 0,
      isRadio: spec.isRadio,
      rawRecord: rec,
      originalNamePrefix: 0,
      favoriteMask: 0,
      scrambled: spec.scrambled,
    );
  }

  /// TSID and network id most channels of the file on [tpIndex] carry.
  (int, int)? _streamIds(ReceiverDatabase db, Db15Layout l, int tpIndex) {
    final votes = <(int, int), int>{};
    for (final c in db.allChannels) {
      if (c.tpId != tpIndex) continue;
      final b = recordLayout(c, l).chBody;
      final key = (_u16(c.rawRecord, b + 4), _u16(c.rawRecord, b + 6));
      votes[key] = (votes[key] ?? 0) + 1;
    }
    if (votes.isEmpty) return null;
    return (votes.entries.toList()..sort((x, y) => y.value - x.value)).first.key;
  }

  /// The channel whose fixed bytes (everything but the name and the fields
  /// [createChannel] writes) are the most common among channels of the
  /// same kind. Preferred, in order: the same encryption, the same number
  /// of audio tracks, the same transponder, else the same satellite (some
  /// bytes, like the record's first flag byte 0x01/0x11, differ between
  /// working channels of one list).
  Channel? _creationTemplate(ReceiverDatabase db, Db15Layout l, NewChannelSpec spec, int tpIndex) {
    var pool = (spec.isRadio ? db.radioChannels : db.tvChannels).where((c) => c.originalIndex >= 0).toList();
    if (pool.isEmpty) return null;
    bool twoAudio(Channel c) => c.rawRecord[recordLayout(c, l).chBody + 32] != 0;
    List<Channel> prefer(List<Channel> all, bool Function(Channel) test) {
      final some = all.where(test).toList();
      return some.isEmpty ? all : some;
    }

    final satId = db.transponders[tpIndex].satId;
    pool = prefer(pool, (c) => (c.rawRecord[recordLayout(c, l).chBody + 9] & 0x10 != 0) == spec.scrambled);
    pool = prefer(pool, (c) => twoAudio(c) == spec.audio.length > 1);
    final onTp = pool.where((c) => c.tpId == tpIndex && c.sid != spec.sid).toList();
    if (onTp.isNotEmpty) {
      pool = onTp;
    } else {
      pool = prefer(pool, (c) => c.tpId < db.transponders.length && db.transponders[c.tpId].satId == satId);
    }
    final groups = <String, List<Channel>>{};
    for (final c in pool) {
      final rl = recordLayout(c, l);
      final r = c.rawRecord;
      final number = rl.combo ? {rl.chKindOff + 1, rl.chKindOff + 2} : const <int>{};
      final sig = StringBuffer('${r.length}:');
      for (var i = 0; i < r.length; i++) {
        if (i >= rl.chNameOff && i < rl.chNameOff + rl.chNameLen) continue;
        if (number.contains(i) || _bodyVariable.contains(i - rl.chBody)) continue;
        sig.write(i - rl.chBody == 10 ? r[i] & ~0x20 : r[i]);
        sig.write(',');
      }
      groups.putIfAbsent(sig.toString(), () => []).add(c);
    }
    return (groups.values.toList()..sort((x, y) => y.length - x.length)).first.first;
  }

  /// Favourite groups byte (body + 8), written only when it changed.
  Uint8List _patchFavorites(Uint8List rec, Channel ch, Db15Layout l) {
    final mask = ch.favoriteMask;
    if (mask == null || rec[l.chBody + 8] == (mask & 0xFF)) return rec;
    final out = identical(rec, ch.rawRecord) ? Uint8List.fromList(rec) : rec;
    out[l.chBody + 8] = mask & 0xFF;
    return out;
  }

  String _satName(Uint8List raw) => DvbText.decode(DvbText.fieldBytes(raw, _satNameStart, _satNameField)).trim();

  /// Orbital position: u16 tenths of a degree at S-12, West when byte 0 has
  /// bit 0x10. Read only, used for grouping. Null for non-satellite entries
  /// and for 32-byte records, which lack that first byte (NET-1TN builds:
  /// the West flag is not known there).
  double? _orbitalPosition(Uint8List raw) {
    if (raw.length < 36) return null;
    final tenths = _u16(raw, raw.length - 12);
    if (tenths == 0 || tenths > 1800) return null;
    return (raw[0] & 0x10) != 0 ? -tenths / 10 : tenths / 10;
  }

  Uint8List _patchSatName(Satellite s, _ArabicStyle style) {
    final name = s.name.trim();
    if (s.rawBytes.length < _satNameStart + _satNameField || name == _satName(s.rawBytes)) {
      return s.rawBytes;
    }
    final rec = Uint8List.fromList(s.rawBytes);
    final List<int> enc;
    final body = Iso88596Codec.encode(name);
    if (containsArabic(name) && style.utf8) {
      enc = DvbText.cut(DvbText.encode(name, utf8Arabic: true, utf8Marker: style.utf8Marker), _satNameField);
    } else if (containsArabic(name)) {
      final max = maxSatelliteNameChars - 1;
      enc = [0x02, ...(body.length > max ? body.sublist(0, max) : body)];
    } else {
      enc = body.length > maxSatelliteNameChars ? body.sublist(0, maxSatelliteNameChars) : body;
    }
    writeTextField(rec, _satNameStart, _satNameField, enc);
    return rec;
  }
}

/// How a file stores Arabic names: most builds use 0x02 + ISO-8859-6, the
/// NET-1TN-LED builds plain UTF-8 (sometimes after 0x02). New names follow
/// the file, so the receiver shows them the same way as its own names.
class _ArabicStyle {
  var _iso = 0, _utf8 = 0, _utf8Marked = 0;

  _ArabicStyle();

  factory _ArabicStyle.of(ReceiverDatabase db) {
    final s = _ArabicStyle();
    if (db.formatMeta['arabicUtf8'] == true) {
      s._utf8 = 1;
      if (db.formatMeta['utf8Marker'] == true) s._utf8Marked = 1;
    }
    return s;
  }

  void add(List<int> name) {
    if (name.isEmpty) return;
    final marked = name[0] == 0x02;
    final text = marked ? name.sublist(1) : name;
    if (!text.any((b) => b >= 0x80)) return;
    if (DvbText.isUtf8Arabic(text)) {
      _utf8++;
      if (marked) _utf8Marked++;
    } else if (marked) {
      _iso++;
    }
  }

  bool get utf8 => _utf8 > _iso;
  bool get utf8Marker => _utf8Marked * 2 > _utf8;
}
