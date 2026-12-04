import 'dart:typed_data';

enum Polarity { horizontal, vertical }

class Satellite {
  final int id;
  String name;
  final Uint8List rawBytes;
  final Map<String, dynamic>? extraJson;

  /// Orbital position in degrees (east positive, west negative) when the file
  /// records it; null otherwise.
  final double? orbitalPosition;

  Satellite({
    required this.id,
    required this.name,
    required this.rawBytes,
    this.extraJson,
    this.orbitalPosition,
  });
}

class Transponder {
  final int id;

  /// Satellite id, or -1 when the format does not record it.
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

  /// The name field exactly as it was in the file, for formats that write it
  /// back unchanged when the name was not edited (GX: name and its padding).
  final Uint8List? rawNameBytes;
  final Map<String, dynamic>? extraJson;

  /// Favourite groups as a bit mask (bit 0 = group 1) for formats that
  /// store one ([FavoriteGroupsFormat]); null elsewhere.
  int? favoriteMask;

  /// Whether the channel is encrypted (CA), for formats that record it;
  /// null when unknown. Read only, never written.
  final bool? scrambled;

  /// Hidden from the TV's channel list, for formats that can hide channels
  /// (LG, Samsung, Chmax); null elsewhere. Written back when changed.
  bool? hidden;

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
    this.rawNameBytes,
    this.extraJson,
    this.favoriteMask,
    this.scrambled,
    this.hidden,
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

  List<Channel> get allChannels => [...tvChannels, ...radioChannels];

  Satellite? satelliteById(int id) {
    if (id < 0) return null;
    for (final s in satellites) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Satellite of a channel via its transponder, or null when the format
  /// does not record it (or the reference is out of range).
  Satellite? satelliteOfChannel(Channel ch) {
    final tp = findTransponder(ch.tpId);
    return tp == null ? null : satelliteById(tp.satId);
  }

  /// Removes channels from the TV and radio lists (records are dropped whole,
  /// no other bytes are touched).
  int removeChannels(Set<Channel> channels) {
    final before = tvChannels.length + radioChannels.length;
    tvChannels.removeWhere(channels.contains);
    radioChannels.removeWhere(channels.contains);
    return before - tvChannels.length - radioChannels.length;
  }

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

  /// Longest channel name (in characters) this format can store.
  int get maxNameChars;

  /// Longest satellite name export() can write (0 = renaming not supported).
  int get maxSatelliteNameChars;

  /// Whether satellite names may contain Arabic in this format.
  bool get satelliteNameAllowsArabic;
  bool canParse(Uint8List bytes);
  ReceiverDatabase parse(Uint8List bytes, {required String fileName});
  Uint8List export(ReceiverDatabase db);
}

/// Formats that keep favourite groups as a per-channel bit mask.
abstract class FavoriteGroupsFormat {
  /// Names of the groups, bit 0 first, as the receiver menu usually shows them.
  List<String> get favoriteGroupNames;
}

/// Formats that can take new transponders (the receiver then finds their
/// channels with a scan).
abstract class TransponderAddingFormat {
  /// Appends a transponder for satellite [satId] to [db] and returns it.
  Transponder addTransponder(ReceiverDatabase db, int satId, int frequencyMhz, int symbolRate, Polarity polarity);
}

/// Formats that can take channels copied from another file of the same
/// kind (merging two lists without duplicates).
abstract class ChannelMergingFormat implements TransponderAddingFormat {
  /// Why the channels of [source] cannot be copied into [target] (their
  /// records are laid out differently), or null when they can.
  String? mergeBlocker(ReceiverDatabase target, ReceiverDatabase source);

  /// A copy of [ch], a channel of [source], that refers to [tp] (a
  /// transponder of [target]). Every other byte of the record is kept.
  Channel adoptChannel(ReceiverDatabase target, ReceiverDatabase source, Channel ch, Transponder tp);
}
