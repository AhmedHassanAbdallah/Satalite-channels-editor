import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/codecs/arabic_codecs.dart';
import 'package:sat_master_editor/core/engine/master_list_engine.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/plugins/chmax/chmax_chl_parser.dart';

void main() {
  group('Arabic Codecs', () {
    test('Windows-1256 round-trip for Arabic channel name', () {
      const original = 'المجد قرآن كريم';
      final encoded = Windows1256Codec.encode(original);
      final decoded = Windows1256Codec.decode(encoded);
      expect(decoded, equals(original));
    });

    test('ISO-8859-6 round-trip for Arabic channel name', () {
      const original = 'مصر قرآن كريم';
      final encoded = Iso88596Codec.encode(original);
      final decoded = Iso88596Codec.decode(encoded);
      expect(decoded, equals(original));
    });
  });

  group('Chmax .chl Parser & MasterListEngine', () {
    test('parses, applies Master List, and exports valid JSON', () {
      final sampleChl = [
        jsonEncode({'Type': 'index', 'Ver': 1, 'Sat': 1, 'TP': 1, 'ChTV': 2, 'CHRadio': 0, 'FAV': 0}),
        jsonEncode({'Type': 'sat', 'Index': 0, 'Name': 'Nilesat', 'Angle': 70, 'Band': 'KU'}),
        jsonEncode({'Type': 'tp', 'Index': 10, 'SatIndex': 0, 'Freq': 12054, 'SR': 27500, 'Pol': 'V', 'FEC': 'auto'}),
        jsonEncode({'Type': 'ch', 'TVType': 'TV', 'Index': 0, 'TPIndex': 10, 'SID': 100, 'Name': 'Old Ch 1', 'VideoPID': 501, 'PcrPID': 501, 'PmtPID': 500}),
        jsonEncode({'Type': 'ch', 'TVType': 'TV', 'Index': 1, 'TPIndex': 10, 'SID': 800, 'Name': 'Al Majd', 'VideoPID': 2310, 'PcrPID': 2310, 'PmtPID': 2218}),
      ].join();

      final parser = ChmaxChlParser();
      final bytes = Uint8List.fromList(utf8.encode(sampleChl));
      expect(parser.canParse(bytes), isTrue);

      final db = parser.parse(bytes, fileName: 'test.chl');
      expect(db.tvChannels.length, 2);

      final report = MasterListEngine.applyMasterList(
        db: db,
        masterList: const [
          MasterListEntry(
            targetOrder: 1,
            customName: 'المجد للقرآن الكريم',
            frequencyMhz: 12054,
            polarity: Polarity.vertical,
            symbolRate: 27500,
            sid: 800,
          ),
        ],
      );

      expect(report.matchedCount, 1);
      expect(db.tvChannels.first.name, 'المجد للقرآن الكريم');
      expect(db.tvChannels.first.sid, 800);

      final exported = parser.export(db);
      final reparsed = parser.parse(exported, fileName: 'out.chl');
      expect(reparsed.tvChannels.first.name, 'المجد للقرآن الكريم');
    });
  });
}
