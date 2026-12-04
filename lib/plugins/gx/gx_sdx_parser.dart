import 'dart:io';
import 'dart:typed_data';
import '../../core/codecs/arabic_codecs.dart';
import '../../core/codecs/text_field.dart';
import '../../core/models/receiver_database.dart';

/// Supports ALL GX .sdx variants found in archive:
/// - GX6605_HD_DatabaseV66.05 (chip=6605)
/// - GX6605H_DatabaseV66.05 (H8/H9/H10 mini XR, chip=6605)
/// - GX_HD_DatabaseV1.00 (H3/H4/H5/H6/H7/Salik, chip=100)
class GxSdxParser implements ReceiverFormatPlugin {
  static const int _headerSize = 64;
  static const int _satRecordSize = 28;
  static const int _radioVpidMarker = 0x1FFF;

  @override
  String get formatId => 'gx_cdx_sdx';

  @override
  String get displayName => 'GX / Qmax / Salik (.sdx)';

  /// export() caps the encoded name body at 30 bytes (single-byte codepage).
  @override
  int get maxNameChars => 30;

  /// Satellite name: bytes 1..15 of the 28-byte record, kept Latin.
  static const int _satNameStart = 1;
  static const int _satNameField = 15;

  @override
  int get maxSatelliteNameChars => _satNameField - 1;

  @override
  bool get satelliteNameAllowsArabic => false;

  @override
  bool canParse(Uint8List bytes) {
    if (bytes.length <= _headerSize + 2) return false;
    final hasCdx = bytes[0] == 0x43 && bytes[1] == 0x44 && bytes[2] == 0x58 && bytes[3] == 0x00;
    // Chipset 6605 or 100 in the analysed files; other GX builds with the same
    // container are accepted too (parse() checks every record marker).
    final hasZlib = bytes[_headerSize] == 0x78;
    return hasCdx && hasZlib;
  }

  @override
  ReceiverDatabase parse(Uint8List bytes, {required String fileName}) {
    final header = Uint8List.fromList(bytes.sublist(0, _headerSize));
    final hbd = ByteData.sublistView(header);
    final satCount = hbd.getUint16(0x20, Endian.little);
    final tpCount = hbd.getUint16(0x22, Endian.little);
    final tvCount = hbd.getUint16(0x24, Endian.little);
    final radioCount = hbd.getUint16(0x26, Endian.little);
    final chipId = hbd.getUint16(0x36, Endian.little);

    final decompressed = Uint8List.fromList(zlib.decode(bytes.sublist(_headerSize)));
    final bd = ByteData.sublistView(decompressed);
    int offset = 0;

    final satellites = <Satellite>[];
    for (int i = 0; i < satCount; i++) {
      final rawSat = Uint8List.fromList(
        decompressed.sublist(offset, offset + _satRecordSize),
      );
      final name = _satName(rawSat);
      satellites.add(Satellite(id: i, name: name, rawBytes: rawSat));
      offset += _satRecordSize;
    }

    final transponders = <Transponder>[];
    for (int i = 0; i < tpCount; i++) {
      if (bd.getUint16(offset, Endian.little) != 0xAAAA) {
        throw FormatException('خطأ في تردد GX #$i عند 0x${offset.toRadixString(16)}');
      }
      final b2 = decompressed[offset + 2];
      final b3 = decompressed[offset + 3];
      final freq = bd.getUint16(offset + 4, Endian.little);
      final sr = bd.getUint16(offset + 6, Endian.little);
      final flags = bd.getUint16(offset + 8, Endian.little);
      final idField = bd.getUint16(offset + 10, Endian.little);

      final provCount = (flags >> 2) & 0x03;
      int extraLen = 0;
      if (provCount == 1) {
        extraLen = _align4(b2);
      } else if (provCount == 2) {
        extraLen = _align4(b2 & 0x0F) + _align4((b2 >> 4) & 0x0F);
      } else if (provCount == 3) {
        extraLen = _align4(b2 & 0x0F) + _align4((b2 >> 4) & 0x0F) + _align4(b3 & 0x0F);
      }

      final recLen = 12 + extraLen;
      final rawTp = Uint8List.fromList(decompressed.sublist(offset, offset + recLen));
      transponders.add(
        Transponder(
          id: idField >> 4,
          satId: idField & 0x0F,
          frequencyMhz: freq,
          symbolRate: sr,
          polarity: (flags & 0x20) != 0 ? Polarity.vertical : Polarity.horizontal,
          flags: flags,
          rawRecord: rawTp,
        ),
      );
      offset += recLen;
    }

    _dropInvalidSatIds(transponders, satCount);

    final tvChannels = <Channel>[];
    final radioChannels = <Channel>[];
    final total = tvCount + radioCount;

    for (int i = 0; i < total; i++) {
      if (offset + 35 > decompressed.length || bd.getUint16(offset, Endian.little) != 0x5555) {
        throw FormatException('خطأ في قناة GX #$i عند 0x${offset.toRadixString(16)}');
      }
      final rawHeader35 = Uint8List.fromList(decompressed.sublist(offset, offset + 35));
      final nameLen = decompressed[offset + 4];
      final audioCount = decompressed[offset + 5];
      final subCount = decompressed[offset + 6];
      final vpid = bd.getUint16(offset + 8, Endian.little);
      final pcrPid = bd.getUint16(offset + 10, Endian.little);
      final sid = bd.getUint16(offset + 12, Endian.little);
      final pmtPid = bd.getUint16(offset + 16, Endian.little);
      final tpId = bd.getUint16(offset + 18, Endian.little);

      final paddedNameLen = _align4(nameLen);
      final nameStart = offset + 35;
      final nameSlice = decompressed.sublist(nameStart, nameStart + nameLen);

      int prefix = 0x06;
      String name = '';
      if (nameSlice.isNotEmpty) {
        prefix = nameSlice[0];
        if (prefix == 0x06) {
          name = Windows1256Codec.decode(nameSlice.sublist(1));
        } else if (prefix == 0x01 || prefix == 0x02 || prefix == 0x05) {
          name = String.fromCharCodes(nameSlice.sublist(1).takeWhile((b) => b != 0));
        } else {
          name = Windows1256Codec.decode(nameSlice);
        }
      }

      final tracksStart = nameStart + paddedNameLen;
      final tracksLen = (audioCount + subCount) * 8;
      final rawTracks = Uint8List.fromList(
        decompressed.sublist(tracksStart, tracksStart + tracksLen),
      );

      final isRadio = vpid == _radioVpidMarker || i >= tvCount;
      final ch = Channel(
        originalIndex: i,
        name: name.trimRight(),
        vpid: vpid,
        pcrPid: pcrPid,
        sid: sid,
        pmtPid: pmtPid,
        tpId: tpId,
        audioCount: audioCount,
        subtitleCount: subCount,
        isRadio: isRadio,
        rawRecord: rawHeader35,
        rawTracksPayload: rawTracks,
        originalNamePrefix: prefix,
      );
      if (isRadio) {
        radioChannels.add(ch);
      } else {
        tvChannels.add(ch);
      }
      offset = tracksStart + tracksLen;
    }

    return ReceiverDatabase(
      formatId: formatId,
      formatLabel: 'GX (Chip $chipId)',
      sourceFileName: fileName,
      rawFileHeader: header,
      satellites: satellites,
      transponders: transponders,
      tvChannels: tvChannels,
      radioChannels: radioChannels,
      rawTailSection: Uint8List.fromList(decompressed.sublist(offset)),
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
      final hdr = Uint8List.fromList(ch.rawRecord);
      final encodedName = _encodeName(ch.name, ch.originalNamePrefix);
      hdr[4] = encodedName.length;
      payload.add(hdr);
      payload.add(encodedName);
      final pad = _align4(encodedName.length) - encodedName.length;
      if (pad > 0) payload.add(Uint8List(pad));
      payload.add(ch.rawTracksPayload);
    }
    payload.add(db.rawTailSection);

    final raw = payload.toBytes();
    final comp = Uint8List.fromList(zlib.encode(raw));

    final outHdr = Uint8List.fromList(db.rawFileHeader);
    final hbd = ByteData.sublistView(outHdr);
    hbd.setUint32(0x1C, raw.length, Endian.little);
    hbd.setUint16(0x20, db.satellites.length, Endian.little);
    hbd.setUint16(0x22, db.transponders.length, Endian.little);
    hbd.setUint16(0x24, db.tvChannels.length, Endian.little);
    hbd.setUint16(0x26, db.radioChannels.length, Endian.little);
    hbd.setUint32(0x38, comp.length, Endian.little);

    return (BytesBuilder(copy: false)
          ..add(outHdr)
          ..add(comp))
        .toBytes();
  }

  Uint8List _encodeName(String name, int originalPrefix) {
    final useAr = containsArabic(name) || originalPrefix == 0x06;
    final prefix = useAr ? 0x06 : (originalPrefix == 0x01 ? 0x01 : 0x06);
    final body = Windows1256Codec.encode(name);
    final capped = body.length > 30 ? body.sublist(0, 30) : body;
    final res = Uint8List(1 + capped.length);
    res[0] = prefix;
    res.setRange(1, res.length, capped);
    return res;
  }

  int _align4(int n) => (n + 3) & ~3;

  String _satName(Uint8List rawSat) =>
      Windows1256Codec.decode(rawSat.sublist(_satNameStart, _satNameStart + _satNameField)).trim();

  /// Original record when the name is unchanged; otherwise only the name
  /// bytes are rewritten.
  Uint8List _patchSatName(Satellite s) {
    final name = s.name.trim();
    if (s.rawBytes.length < _satNameStart + _satNameField || name == _satName(s.rawBytes)) {
      return s.rawBytes;
    }
    final rec = Uint8List.fromList(s.rawBytes);
    final enc = Windows1256Codec.encode(name);
    writeTextField(
      rec,
      _satNameStart,
      _satNameField,
      enc.length > maxSatelliteNameChars ? enc.sublist(0, maxSatelliteNameChars) : enc,
    );
    return rec;
  }
}

/// Replaces satellite references that point outside the satellite table with -1
/// (display only: transponder bytes are exported from rawRecord unchanged).
void _dropInvalidSatIds(List<Transponder> tps, int satCount) {
  if (tps.every((t) => t.satId >= 0 && t.satId < satCount)) return;
  for (int i = 0; i < tps.length; i++) {
    final t = tps[i];
    tps[i] = Transponder(
      id: t.id,
      satId: -1,
      frequencyMhz: t.frequencyMhz,
      symbolRate: t.symbolRate,
      polarity: t.polarity,
      flags: t.flags,
      rawRecord: t.rawRecord,
      extraJson: t.extraJson,
    );
  }
}
