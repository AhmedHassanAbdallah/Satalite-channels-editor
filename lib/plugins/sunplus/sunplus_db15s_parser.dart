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
class SunplusDb15sParser implements ReceiverFormatPlugin, FavoriteGroupsFormat, ChannelMergingFormat {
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
  /// bit 0x10. Read only, used for grouping. Null for non-satellite entries.
  double? _orbitalPosition(Uint8List raw) {
    if (raw.length < 16) return null;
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
