import 'dart:typed_data';

enum Polarity { horizontal, vertical }

class Satellite {
  final int id;
  String name;
  final Uint8List rawBytes;
  final Map<String, dynamic>? extraJson;

  Satellite({
    required this.id,
    required this.name,
    required this.rawBytes,
    this.extraJson,
  });
}

class Transponder {
  final int id;
  final int satId;
  int frequencyMhz;
  int symbolRate;
  Polarity polarity;
  int flags;
  final Uint8List rawRecord;
  final Map<String, dynamic>? extraJson;

  Transponder({
    required this.id,
    required this.satId,
    required this.frequencyMhz,
    required this.symbolRate,
    required this.polarity,
    required this.flags,
    required this.rawRecord,
    this.extraJson,
  });

  String get polarityLabel => polarity == Polarity.vertical ? 'V' : 'H';
}

class Channel {
  final int originalIndex;
  String name;
  final int vpid;
  final int pcrPid;
  final int sid;
  final int pmtPid;
  final int tpId;
  final int audioCount;
  final int subtitleCount;
  final bool isRadio;

  /// Preserved native binary/JSON fields for 100% lossless round-trip export.
  final Uint8List rawRecord;
  final Uint8List rawTracksPayload;
  final int originalNamePrefix;
  final Map<String, dynamic>? extraJson;

  Channel({
    required this.originalIndex,
    required this.name,
    required this.vpid,
    required this.pcrPid,
    required this.sid,
    required this.pmtPid,
    required this.tpId,
    this.audioCount = 1,
    this.subtitleCount = 0,
    required this.isRadio,
    required this.rawRecord,
    Uint8List? rawTracksPayload,
    this.originalNamePrefix = 0x06,
    this.extraJson,
  }) : rawTracksPayload = rawTracksPayload ?? Uint8List(0);
}

class MasterListEntry {
  final int targetOrder;
  final String customName;
  final int frequencyMhz;
  final Polarity polarity;
  final int symbolRate;
  final int? sid;
  final String category;

  const MasterListEntry({
    required this.targetOrder,
    required this.customName,
    required this.frequencyMhz,
    required this.polarity,
    required this.symbolRate,
    this.sid,
    this.category = 'عام',
  });
}

class ReceiverDatabase {
  final String formatId;
  final String formatLabel;
  final String sourceFileName;
  final Uint8List rawFileHeader;
  final List<Satellite> satellites;
  final List<Transponder> transponders;
  final List<Channel> tvChannels;
  final List<Channel> radioChannels;
  final Uint8List rawTailSection;
  final Map<String, dynamic> formatMeta;

  ReceiverDatabase({
    required this.formatId,
    required this.formatLabel,
    required this.sourceFileName,
    required this.rawFileHeader,
    required this.satellites,
    required this.transponders,
    required this.tvChannels,
    required this.radioChannels,
    required this.rawTailSection,
    this.formatMeta = const {},
  });

  Transponder? findTransponder(int tpId) {
    for (final tp in transponders) {
      if (tp.id == tpId) return tp;
    }
    if (tpId >= 0 && tpId < transponders.length) {
      return transponders[tpId];
    }
    return null;
  }
}

abstract class ReceiverFormatPlugin {
  String get formatId;
  String get displayName;
  bool canParse(Uint8List bytes);
  ReceiverDatabase parse(Uint8List bytes, {required String fileName});
  Uint8List export(ReceiverDatabase db);
}
