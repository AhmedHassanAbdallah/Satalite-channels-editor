import 'dart:io';
import 'dart:typed_data';
import '../../core/codecs/arabic_codecs.dart';
import '../../core/codecs/text_field.dart';
import '../../core/models/receiver_database.dart';

/// Supports ALL GX .sdx variants found in archive:
/// - GX6605_HD_DatabaseV66.05 (chip=6605)
/// - GX6605H_DatabaseV66.05 (H8/H9/H10 mini XR, chip=6605)
/// - GX_HD_DatabaseV1.00 (H3/H4/H5/H6/H7/Salik, chip=100)
///
/// The two chips pack the same fields differently (checked on four pairs of
/// the same lists saved by both chips: every transponder matches):
/// - transponder flags: provider count `(flags >> 2) & 7` (6605) or
///   `flags & 7` (100); polarity bit `0x20` or `0x08`; satellite index
///   `(flags >> 12) | (idField & 0x0F) << 4` or `flags >> 10`; transponder id
///   `idField >> 4` or `idField >> 2`.
/// - channels: 35 or 42-byte header (6605) or 36-byte header (100); chip 100
///   adds 4 bytes after the tracks when bit `0x40` of header byte `0x17` is
///   set, the 42-byte header when bit `0x40` of byte `0x1B` is set (checked
///   on 8 real H8/H9/H10 lists with ~1100 such channels each).
typedef _GxChannels = (List<Channel>, List<Channel>, int);

class GxSdxParser implements ReceiverFormatPlugin, ChannelDescribingFormat {
  static const int _headerSize = 64;
  static const int _satRecordSize = 28;

  @override
  String get formatId => 'gx_cdx_sdx';

  @override
  String get displayName => 'GX / Qmax / Salik (.sdx)';

  /// export() caps the encoded name body at 30 bytes (single-byte codepage).
  @override
  int get maxNameChars => 30;

  /// Satellite name: bytes 1..15 of the 28-byte record (0..14 on chip 100),
  /// kept Latin.
  static const int _satNameStart = 1;
  static const int _satNameField = 15;

  @override
  int get maxSatelliteNameChars => _satNameField - 1;

  @override
  bool get satelliteNameAllowsArabic => false;

  /// The first audio PID is at the start of the tracks (checked against
  /// KingOfSat); its stream type is not known, so it is taken as MPEG.
  @override
  NewChannelSpec describeChannel(ReceiverDatabase db, Channel ch) {
    final t = ch.rawTracksPayload;
    final a = ch.audioCount > 0 && t.length >= 2 ? (t[0] | t[1] << 8) & 0x1FFF : 0;
    return basicChannelSpec(ch, audio: [if (a != 0 && a != 0x1FFF) NewAudioTrack(a)]);
  }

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
    final chip100 = chipId == 100;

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

      // Provider names follow the record: one length in b2, or one nibble each
      // (b2 low, b2 high, b3 low, b3 high) for 2..4 providers.
      final provCount = chip100 ? flags & 0x07 : (flags >> 2) & 0x07;
      if (provCount > 4) {
        throw FormatException('خطأ في تردد GX #$i عند 0x${offset.toRadixString(16)}');
      }
      int extraLen = 0;
      if (provCount == 1) {
        extraLen = _align4(b2);
      } else {
        final lengths = [b2 & 0x0F, b2 >> 4, b3 & 0x0F, b3 >> 4];
        for (var k = 0; k < provCount; k++) {
          extraLen += _align4(lengths[k]);
        }
      }

      final recLen = 12 + extraLen;
      final rawTp = Uint8List.fromList(decompressed.sublist(offset, offset + recLen));
      transponders.add(
        Transponder(
          id: chip100 ? idField >> 2 : idField >> 4,
          satId: chip100 ? flags >> 10 : (flags >> 12) | ((idField & 0x0F) << 4),
          frequencyMhz: freq,
          symbolRate: sr,
          polarity: (flags & (chip100 ? 0x08 : 0x20)) != 0 ? Polarity.vertical : Polarity.horizontal,
          flags: flags,
          rawRecord: rawTp,
        ),
      );
      offset += recLen;
    }

    _dropInvalidSatIds(transponders, satCount);

    // The channel header is 35 bytes (6605 HD), 36 (chip 100) or 42 (6605H:
    // H8/H9/H10 mini XR); the size is not stored, so the one under which
    // every record lines up is used.
    final total = tvCount + radioCount;
    final tpIds = {for (final t in transponders) t.id};
    _GxChannels? found;
    FormatException? firstError;
    for (final size in chip100 ? const [36] : const [35, 42]) {
      try {
        found = _readChannels(decompressed, offset, total, tvCount, size, chip100, tpIds);
        break;
      } on FormatException catch (e) {
        firstError ??= e;
      }
    }
    if (found == null) throw firstError!;
    final (tvChannels, radioChannels, end) = found;
    offset = end;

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
      // Unchanged files are written back as they were (another zlib would
      // compress the same records to different bytes).
      formatMeta: {'original': bytes, 'payload': decompressed},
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
      // An unedited name keeps its exact bytes, padding included (some names
      // end in spaces that the shown name drops, and some pads are not zero).
      final original = ch.rawNameBytes;
      final originalLen = ch.rawRecord[4];
      if (original != null &&
          original.length == _align4(originalLen) &&
          ch.name == _decodeName(Uint8List.sublistView(original, 0, originalLen))) {
        payload.add(hdr);
        payload.add(original);
      } else {
        final encodedName = _encodeName(ch.name, ch.originalNamePrefix);
        hdr[4] = encodedName.length;
        payload.add(hdr);
        payload.add(encodedName);
        final pad = _align4(encodedName.length) - encodedName.length;
        if (pad > 0) payload.add(Uint8List(pad));
      }
      payload.add(ch.rawTracksPayload);
    }
    payload.add(db.rawTailSection);

    final raw = payload.toBytes();
    final original = db.formatMeta['original'];
    final origPayload = db.formatMeta['payload'];
    if (original is Uint8List &&
        origPayload is Uint8List &&
        _same(raw, origPayload) &&
        db.satellites.length == ByteData.sublistView(original).getUint16(0x20, Endian.little) &&
        db.tvChannels.length == ByteData.sublistView(original).getUint16(0x24, Endian.little)) {
      return Uint8List.fromList(original);
    }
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

  String _decodeName(Uint8List nameSlice) {
    if (nameSlice.isEmpty) return '';
    final prefix = nameSlice[0];
    final String name;
    if (prefix == 0x06) {
      name = Windows1256Codec.decode(nameSlice.sublist(1));
    } else if (prefix == 0x01 || prefix == 0x02 || prefix == 0x05) {
      name = String.fromCharCodes(nameSlice.sublist(1).takeWhile((b) => b != 0));
    } else {
      name = Windows1256Codec.decode(nameSlice);
    }
    return name.trimRight();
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

  /// Reads [total] channel records of [headerSize] bytes from [start]. Fails
  /// when a record marker is missing or a channel points to a transponder
  /// that does not exist.
  _GxChannels _readChannels(
    Uint8List data,
    int start,
    int total,
    int tvCount,
    int headerSize,
    bool chip100,
    Set<int> tpIds,
  ) {
    final bd = ByteData.sublistView(data);
    final tv = <Channel>[];
    final radio = <Channel>[];
    var offset = start;
    for (int i = 0; i < total; i++) {
      if (offset + headerSize > data.length || bd.getUint16(offset, Endian.little) != 0x5555) {
        throw FormatException('خطأ في قناة GX #$i عند 0x${offset.toRadixString(16)}');
      }
      final rawHeader = Uint8List.fromList(data.sublist(offset, offset + headerSize));
      final nameLen = data[offset + 4];
      final audioCount = data[offset + 5];
      final subCount = data[offset + 6];
      final vpid = bd.getUint16(offset + 8, Endian.little);
      final pcrPid = bd.getUint16(offset + 10, Endian.little);
      // PMT at +12, SID at +16 (checked against KingOfSat on 9 ready lists).
      final pmtPid = bd.getUint16(offset + 12, Endian.little);
      final sid = bd.getUint16(offset + 16, Endian.little);
      final tpId = bd.getUint16(offset + 18, Endian.little);
      if (tpIds.isNotEmpty && !tpIds.contains(tpId)) {
        throw FormatException('خطأ في قناة GX #$i عند 0x${offset.toRadixString(16)}');
      }

      final nameStart = offset + headerSize;
      final tracksStart = nameStart + _align4(nameLen);
      // Tracks, plus 4 optional bytes (kept with the tracks): chip 100 when
      // header byte 0x17 has 0x40, the 42-byte header when byte 0x1B has it.
      final extra = chip100 ? (rawHeader[0x17] & 0x40) != 0 : headerSize == 42 && (rawHeader[0x1B] & 0x40) != 0;
      final tracksLen = (audioCount + subCount) * 8 + (extra ? 4 : 0);
      if (tracksStart + tracksLen > data.length) {
        throw FormatException('خطأ في قناة GX #$i عند 0x${offset.toRadixString(16)}');
      }
      final nameSlice = Uint8List.sublistView(data, nameStart, nameStart + nameLen);

      // The header counts are the receiver's own split: data services with
      // no video (vpid 0x1FFF) can sit in the TV section and must stay there.
      final isRadio = i >= tvCount;
      final ch = Channel(
        originalIndex: i,
        name: _decodeName(nameSlice),
        vpid: vpid,
        pcrPid: pcrPid,
        sid: sid,
        pmtPid: pmtPid,
        tpId: tpId,
        audioCount: audioCount,
        subtitleCount: subCount,
        isRadio: isRadio,
        rawRecord: rawHeader,
        rawTracksPayload: Uint8List.fromList(data.sublist(tracksStart, tracksStart + tracksLen)),
        originalNamePrefix: nameSlice.isNotEmpty ? nameSlice[0] : 0x06,
        rawNameBytes: Uint8List.fromList(data.sublist(nameStart, tracksStart)),
      );
      (isRadio ? radio : tv).add(ch);
      offset = tracksStart + tracksLen;
    }
    return (tv, radio, offset);
  }

  int _align4(int n) => (n + 3) & ~3;

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Chip 6605 starts the name with a 0x01 byte; chip 100 has none.
  static int _satNameAt(Uint8List rawSat) => rawSat.isNotEmpty && rawSat[0] < 0x20 ? _satNameStart : 0;

  String _satName(Uint8List rawSat) {
    final at = _satNameAt(rawSat);
    return Windows1256Codec.decode(rawSat.sublist(at, at + _satNameField)).trim();
  }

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
      _satNameAt(rec),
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
