import 'dart:typed_data';
import '../../core/codecs/arabic_codecs.dart';
import '../../core/codecs/text_field.dart';
import '../../core/models/receiver_database.dart';

/// Supports Sunplus db15S (.bin) files (Daqi, Vanilla HSP V1/V2/V3/2517,
/// Multistream 1/2/3/4, 90% 702, BlueMenu, NET_1TN_LED, etc.).
/// Automatically solves (satSize, tpSize, channelSize, tailSize) per firmware variant.
class SunplusDb15sParser implements ReceiverFormatPlugin {
  static const int _headerSize = 24;

  @override
  String get formatId => 'sunplus_db15s';

  @override
  String get displayName => 'Sunplus db15S (.bin)';

  /// 38-byte (records < 88 B) or 42-byte name field, minus marker and terminator.
  @override
  int get maxNameChars => 36;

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
    return bytes[0] == 0x64 && // 'd'
        bytes[1] == 0x62 && // 'b'
        bytes[2] == 0x31 && // '1'
        bytes[3] == 0x35 && // '5'
        bytes[4] == 0x53; // 'S'
  }

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final bd = ByteData.sublistView(bytes);
    final tpCount = bd.getUint32(8, Endian.little);
    final tvCount = bd.getUint32(12, Endian.little);
    final radioCount = bd.getUint32(16, Endian.little);
    final satCount = bd.getUint32(20, Endian.little);
    final totalCh = tvCount + radioCount;

    final layout = _detectLayout(bytes, satCount, tpCount, totalCh);
    if (layout == null) {
      throw const FormatException(
        'تعذر تحديد أبعاد سجلات ملف Sunplus db15S هذا تلقائياً.',
      );
    }

    final (satSz, tpSz, chSz, tailSz, freqOff) = layout;
    int offset = _headerSize;

    // 1. Satellites
    final satellites = <Satellite>[];
    for (int i = 0; i < satCount; i++) {
      final rawSat = Uint8List.fromList(bytes.sublist(offset, offset + satSz));
      satellites.add(
        Satellite(
          id: i,
          name: _satName(rawSat),
          rawBytes: rawSat,
          orbitalPosition: _orbitalPosition(rawSat),
        ),
      );
      offset += satSz;
    }

    // 2. Transponders
    final transponders = <Transponder>[];
    for (int i = 0; i < tpCount; i++) {
      final rawTp = Uint8List.fromList(bytes.sublist(offset, offset + tpSz));
      final tbd = ByteData.sublistView(rawTp);
      final freq = tbd.getUint16(freqOff, Endian.little);
      final sr = tbd.getUint16(freqOff + 2, Endian.little);
      final polByte = rawTp[freqOff + 8];
      // Satellite index: u16 at core +4 (standard family, see the db15 notes
      // in git history: docs/formats/sunplus-db15.md). Read only.
      final satIdx = freqOff + 6 <= tpSz ? tbd.getUint16(freqOff + 4, Endian.little) : -1;
      transponders.add(
        Transponder(
          id: i,
          satId: satIdx < satCount ? satIdx : -1,
          frequencyMhz: freq,
          symbolRate: sr,
          polarity: polByte == 0 ? Polarity.vertical : Polarity.horizontal,
          flags: polByte,
          rawRecord: rawTp,
        ),
      );
      offset += tpSz;
    }

    // 3. Channels (TV + Radio)
    final tvChannels = <Channel>[];
    final radioChannels = <Channel>[];

    for (int i = 0; i < totalCh; i++) {
      final rawCh = Uint8List.fromList(bytes.sublist(offset, offset + chSz));
      final cbd = ByteData.sublistView(rawCh);
      final nameFieldLen = chSz >= 88 ? 42 : 38;
      final nameBytes = rawCh.sublist(2, 2 + nameFieldLen);
      final name = _decodeSunplusText(nameBytes);

      final tpId = cbd.getUint16(44, Endian.little);
      final pmtPid = cbd.getUint16(46, Endian.little);
      final vpid = cbd.getUint16(56, Endian.little);
      final pcrPid = cbd.getUint16(80, Endian.little);
      final sid = cbd.getUint16(82, Endian.little);

      final isRadio = i >= tvCount || vpid == 0x1FFF;
      final ch = Channel(
        originalIndex: i,
        name: name.trimRight(),
        vpid: vpid,
        pcrPid: pcrPid,
        sid: sid,
        pmtPid: pmtPid,
        tpId: tpId,
        isRadio: isRadio,
        rawRecord: rawCh,
        originalNamePrefix: nameBytes.isNotEmpty && nameBytes[0] == 0x02 ? 0x02 : 0x00,
      );

      if (isRadio) {
        radioChannels.add(ch);
      } else {
        tvChannels.add(ch);
      }
      offset += chSz;
    }

    final tail = Uint8List.fromList(bytes.sublist(offset));

    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: 'Sunplus db15S (CH=${chSz}B)',
      sourceFileName: fileName,
      rawFileHeader: Uint8List.fromList(bytes.sublist(0, _headerSize)),
      satellites: satellites,
      transponders: transponders,
      tvChannels: tvChannels,
      radioChannels: radioChannels,
      rawTailSection: tail,
      formatMeta: {'satSz': satSz, 'tpSz': tpSz, 'chSz': chSz, 'tailSz': tailSz},
    );
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final out = BytesBuilder(copy: false);
    final hdr = Uint8List.fromList(db.rawFileHeader);
    final hbd = ByteData.sublistView(hdr);
    hbd.setUint32(8, db.transponders.length, Endian.little);
    hbd.setUint32(12, db.tvChannels.length, Endian.little);
    hbd.setUint32(16, db.radioChannels.length, Endian.little);
    hbd.setUint32(20, db.satellites.length, Endian.little);
    out.add(hdr);

    for (final s in db.satellites) {
      out.add(_patchSatName(s));
    }
    for (final t in db.transponders) {
      out.add(t.rawRecord);
    }

    for (final ch in [...db.tvChannels, ...db.radioChannels]) {
      final rec = Uint8List.fromList(ch.rawRecord);
      // Same name field length as parse(): never touch bytes outside it.
      final nameFieldLen = rec.length >= 88 ? 42 : 38;
      final encoded = _encodeSunplusText(ch.name, nameFieldLen);
      rec.setRange(2, 2 + nameFieldLen, encoded);
      out.add(rec);
    }

    out.add(db.rawTailSection);
    return out.toBytes();
  }

  (int, int, int, int, int)? _detectLayout(
    Uint8List d,
    int satC,
    int tpC,
    int totalCh,
  ) {
    if (totalCh == 0 || tpC == 0) return null;
    final bd = ByteData.sublistView(d);
    for (final tailSz in [0, 532, 2, 4, 568]) {
      for (final satSz in [36, 32, 40, 44, 48, 52]) {
        final tp0 = _headerSize + satC * satSz;
        if (tp0 + 80 >= d.length) continue;
        for (final tpSz in [36, 32, 16, 20, 24, 28, 40, 44, 48]) {
          final rem = d.length - tailSz - _headerSize - satC * satSz - tpC * tpSz;
          if (rem > 0 && rem % totalCh == 0) {
            final chSz = rem ~/ totalCh;
            if (chSz >= 80 && chSz <= 128 && chSz % 4 == 0) {
              for (final foff in [16, 0, 20]) {
                if (foff + 2 <= tpSz && tp0 + tpSz + foff + 2 <= d.length) {
                  final f0 = bd.getUint16(tp0 + foff, Endian.little);
                  final f1 = bd.getUint16(tp0 + tpSz + foff, Endian.little);
                  if (f0 >= 3000 && f0 <= 13000 && f1 >= 3000 && f1 <= 13000) {
                    return (satSz, tpSz, chSz, tailSz, foff);
                  }
                }
              }
            }
          }
        }
      }
    }
    return null;
  }

  String _satName(Uint8List rawSat) =>
      _decodeSunplusText(rawSat.sublist(_satNameStart, rawSat.length < 28 ? rawSat.length : 28)).trim();

  /// Orbital position: u16 tenths of a degree at S-12, West when byte 0 has
  /// bit 0x10 (db15 notes in git history). Read only, used for grouping.
  double? _orbitalPosition(Uint8List rawSat) {
    if (rawSat.length < 16) return null;
    final tenths = ByteData.sublistView(rawSat).getUint16(rawSat.length - 12, Endian.little);
    if (tenths == 0 || tenths > 1800) return null;
    final deg = tenths / 10;
    return (rawSat[0] & 0x10) != 0 ? -deg : deg;
  }

  /// Original record when the name is unchanged; otherwise only the name
  /// bytes are rewritten.
  Uint8List _patchSatName(Satellite s) {
    final name = s.name.trim();
    if (s.rawBytes.length < _satNameStart + _satNameField || name == _satName(s.rawBytes)) {
      return s.rawBytes;
    }
    final rec = Uint8List.fromList(s.rawBytes);
    final List<int> enc;
    if (containsArabic(name)) {
      final body = Iso88596Codec.encode(name);
      final max = maxSatelliteNameChars - 1;
      enc = [0x02, ...(body.length > max ? body.sublist(0, max) : body)];
    } else {
      final body = Iso88596Codec.encode(name);
      enc = body.length > maxSatelliteNameChars ? body.sublist(0, maxSatelliteNameChars) : body;
    }
    writeTextField(rec, _satNameStart, _satNameField, enc);
    return rec;
  }

  String _decodeSunplusText(List<int> slice) {
    if (slice.isEmpty) return '';
    if (slice[0] == 0x02) {
      return Iso88596Codec.decode(slice.sublist(1));
    }
    return Iso88596Codec.decode(slice);
  }

  Uint8List _encodeSunplusText(String text, int fixedLen) {
    final out = Uint8List(fixedLen);
    if (containsArabic(text)) {
      out[0] = 0x02;
      final enc = Iso88596Codec.encode(text);
      final maxCopy = enc.length > fixedLen - 2 ? fixedLen - 2 : enc.length;
      out.setRange(1, 1 + maxCopy, enc);
    } else {
      final enc = Iso88596Codec.encode(text);
      final maxCopy = enc.length > fixedLen - 1 ? fixedLen - 1 : enc.length;
      out.setRange(0, maxCopy, enc);
    }
    return out;
  }
}
