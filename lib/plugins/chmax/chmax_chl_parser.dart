import 'dart:convert';
import 'dart:typed_data';
import '../../core/models/receiver_database.dart';

/// Supports Chmax (.chl) concatenated UTF-8 JSON channel lists.
class ChmaxChlParser implements ReceiverFormatPlugin {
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
    final prefix = utf8.decode(bytes.sublist(0, 20), allowMalformed: true);
    return prefix.startsWith('{"Type":"index"');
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

    for (final obj in objects) {
      final type = obj['Type'];
      if (type == 'index' || type == 'fav') {
        preservedMetaObjects.add(obj);
      } else if (type == 'sat') {
        satellites.add(
          Satellite(
            id: (obj['Index'] as num).toInt(),
            name: (obj['Name'] ?? '').toString(),
            rawBytes: Uint8List(0),
            extraJson: obj,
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
        );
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
      formatMeta: {'metaObjects': preservedMetaObjects},
    );
  }

  @override
  Uint8List export(ReceiverDatabase db) {
    final buf = StringBuffer();
    final metaObjects = (db.formatMeta['metaObjects'] as List<Map<String, dynamic>>?) ?? [];

    for (final obj in metaObjects) {
      if (obj['Type'] == 'index') {
        final copy = Map<String, dynamic>.from(obj);
        copy['Sat'] = db.satellites.length;
        copy['TP'] = db.transponders.length;
        copy['ChTV'] = db.tvChannels.length;
        copy['CHRadio'] = db.radioChannels.length;
        buf.write(jsonEncode(copy));
      } else {
        buf.write(jsonEncode(obj));
      }
    }

    for (final s in db.satellites) {
      final obj = Map<String, dynamic>.from(s.extraJson ?? {});
      obj['Name'] = s.name;
      buf.write(jsonEncode(obj));
    }
    for (final t in db.transponders) {
      buf.write(jsonEncode(t.extraJson));
    }
    for (int i = 0; i < db.tvChannels.length; i++) {
      final ch = db.tvChannels[i];
      final obj = Map<String, dynamic>.from(ch.extraJson ?? {});
      obj['Index'] = i;
      obj['Name'] = ch.name;
      buf.write(jsonEncode(obj));
    }
    for (int i = 0; i < db.radioChannels.length; i++) {
      final ch = db.radioChannels[i];
      final obj = Map<String, dynamic>.from(ch.extraJson ?? {});
      obj['Index'] = i;
      obj['Name'] = ch.name;
      buf.write(jsonEncode(obj));
    }

    return Uint8List.fromList(utf8.encode(buf.toString()));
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
          result.add(jsonDecode(input.substring(start, i + 1)) as Map<String, dynamic>);
          start = -1;
        }
      }
    }
    return result;
  }
}
