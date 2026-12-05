import 'dart:typed_data';
import '../../core/codecs/arabic_codecs.dart';
import '../../core/codecs/text_field.dart';
import '../../core/models/receiver_database.dart';

/// Supports Sunplus Gold Menu SIPDB (.bin) files (Menu_G / Menu_T).
/// Verified layout: 32-byte header + sat*36 + tp*16 + (tv+radio)*88
/// Checksum at offset 0x08 = 32-bit unsigned byte sum of payload[32..end].
class SunplusSipdbParser implements ReceiverFormatPlugin {
  static const int _headerSize = 32;
  static const int _satSize = 36;
  static const int _tpSize = 16;
  static const int _chSize = 88;

  @override
  String get formatId => 'sunplus_sipdb';

  @override
  String get displayName => 'Sunplus Gold Menu SIPDB (.bin)';

  /// 38-byte name field, minus marker and terminator.
  @override
  int get maxNameChars => 36;

  /// Satellite name: bytes 4..23 of the 36-byte record, kept Latin.
  static const int _satNameStart = 4;
  static const int _satNameField = 20;

  @override
  int get maxSatelliteNameChars => _satNameField - 1;

  @override
  bool get satelliteNameAllowsArabic => false;

  @override
  bool canParse(Uint8List bytes) {
    if (bytes.length < 128) return false;
    return bytes[0] == 0x30 &&
        bytes[1] == 0x00 &&
        bytes[2] == 0x49 && // 'I'
        bytes[3] == 0x53 && // 'S'
        bytes[14] == 0x53 && // 'S'
        bytes[15] == 0x49; // 'I' ('SIPSATA')
  }

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final bd = ByteData.sublistView(bytes);
    final satCount = bytes[23];
    final tpCount = bd.getUint16(24, Endian.little);
    final tvCount = bd.getUint16(26, Endian.little);
    final radioCount = bd.getUint16(28, Endian.little);

    int offset = _headerSize;
    final satellites = <Satellite>[];
    for (int i = 0; i < satCount; i++) {
      final raw = Uint8List.fromList(bytes.sublist(offset, offset + _satSize));
      satellites.add(Satellite(id: i, name: _satName(raw), rawBytes: raw));
      offset += _satSize;
    }

    final transponders = <Transponder>[];
    for (int i = 0; i < tpCount; i++) {
      final raw = Uint8List.fromList(bytes.sublist(offset, offset + _tpSize));
      final tbd = ByteData.sublistView(raw);
      // Satellite index: u16 at +4, same core layout as the 16-byte db15
      // transponder. Read only; -1 when out of range.
      final satIdx = tbd.getUint16(4, Endian.little);
      transponders.add(
        Transponder(
          id: i,
          satId: satIdx < satCount ? satIdx : -1,
          frequencyMhz: tbd.getUint16(0, Endian.little),
          symbolRate: tbd.getUint16(2, Endian.little),
          polarity: raw[8] == 0 ? Polarity.vertical : Polarity.horizontal,
          flags: raw[8],
          rawRecord: raw,
        ),
      );
      offset += _tpSize;
    }

    final tvChannels = <Channel>[];
    final radioChannels = <Channel>[];
    final total = tvCount + radioCount;

    for (int i = 0; i < total; i++) {
      final raw = Uint8List.fromList(bytes.sublist(offset, offset + _chSize));
      final cbd = ByteData.sublistView(raw);
      final name = _decodeText(raw.sublist(2, 40));
      final tpId = cbd.getUint16(40, Endian.little);
      // SID at 42, PMT at 82 (checked against KingOfSat on 4 ready lists).
      final sid = cbd.getUint16(42, Endian.little);
      final vpid = cbd.getUint16(52, Endian.little);
      final pcrPid = cbd.getUint16(80, Endian.little);
      final pmtPid = cbd.getUint16(82, Endian.little);

      // The header counts are the receiver's own split: data services with
      // no video (vpid 0x1FFF) can sit in the TV section and must stay there.
      final isRadio = i >= tvCount;
      final ch = Channel(
        originalIndex: i,
        name: name.trimRight(),
        vpid: vpid,
        pcrPid: pcrPid,
        sid: sid,
        pmtPid: pmtPid,
        tpId: tpId,
        isRadio: isRadio,
        rawRecord: raw,
      );
      if (isRadio) {
        radioChannels.add(ch);
      } else {
        tvChannels.add(ch);
      }
      offset += _chSize;
    }

    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: displayName,
      sourceFileName: fileName,
      rawFileHeader: Uint8List.fromList(bytes.sublist(0, _headerSize)),
      satellites: satellites,
      transponders: transponders,
      tvChannels: tvChannels,
      radioChannels: radioChannels,
      rawTailSection: Uint8List.fromList(bytes.sublist(offset)),
    );
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final payload = BytesBuilder(copy: false);
    for (final s in db.satellites) {
      payload.add(_patchSatName(s));
    }
    for (final t in db.transponders) {
      payload.add(t.rawRecord);
    }
    for (final ch in [...db.tvChannels, ...db.radioChannels]) {
      payload.add(_patchChannelName(ch));
    }
    payload.add(db.rawTailSection);

    final body = payload.toBytes();
    int byteSum = 0;
    for (final b in body) {
      byteSum = (byteSum + b) & 0xFFFFFFFF;
    }

    final hdr = Uint8List.fromList(db.rawFileHeader);
    final hbd = ByteData.sublistView(hdr);
    hbd.setUint32(4, body.length, Endian.little);
    hbd.setUint32(8, byteSum, Endian.little); // Critical SIPDB checksum!
    hdr[23] = db.satellites.length;
    hbd.setUint16(24, db.transponders.length, Endian.little);
    hbd.setUint16(26, db.tvChannels.length, Endian.little);
    hbd.setUint16(28, db.radioChannels.length, Endian.little);

    return (BytesBuilder(copy: false)
          ..add(hdr)
          ..add(body))
        .toBytes();
  }

  String _satName(Uint8List raw) => _decodeText(raw.sublist(_satNameStart, _satNameStart + _satNameField)).trim();

  /// Original record when the name is unchanged; otherwise only the name
  /// bytes are rewritten (the checksum is recomputed by export()).
  Uint8List _patchSatName(Satellite s) {
    final name = s.name.trim();
    if (s.rawBytes.length < _satNameStart + _satNameField || name == _satName(s.rawBytes)) {
      return s.rawBytes;
    }
    final rec = Uint8List.fromList(s.rawBytes);
    final enc = Iso88596Codec.encode(name);
    writeTextField(
      rec,
      _satNameStart,
      _satNameField,
      enc.length > maxSatelliteNameChars ? enc.sublist(0, maxSatelliteNameChars) : enc,
    );
    return rec;
  }

  String _decodeText(List<int> slice) {
    if (slice.isEmpty) return '';
    return slice[0] == 0x02 ? Iso88596Codec.decode(slice.sublist(1)) : Iso88596Codec.decode(slice);
  }

  /// Original record when the name is unchanged; otherwise only the old and
  /// new name bytes of the 38-byte field (2..39) are rewritten.
  Uint8List _patchChannelName(Channel ch) {
    final rec = ch.rawRecord;
    if (ch.name == _decodeText(rec.sublist(2, 40)).trimRight()) return rec;
    final out = Uint8List.fromList(rec);
    final body = Iso88596Codec.encode(ch.name);
    final arabic = containsArabic(ch.name);
    final max = arabic ? 36 : 37;
    final enc = [if (arabic) 0x02, ...(body.length > max ? body.sublist(0, max) : body)];
    writeTextField(out, 2, 38, enc);
    return out;
  }
}
