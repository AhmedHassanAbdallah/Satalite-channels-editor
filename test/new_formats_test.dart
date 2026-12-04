import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sat_master_editor/core/models/receiver_database.dart';
import 'package:sat_master_editor/plugins/hisilicon/hisilicon_xml_parser.dart';
import 'package:sat_master_editor/plugins/registry.dart';
import 'package:sat_master_editor/plugins/sqlite_bytes.dart';
import 'package:sat_master_editor/plugins/tv/lg_tll_parser.dart';
import 'package:sat_master_editor/plugins/tv/samsung_zip_parser.dart';
import 'package:sat_master_editor/plugins/twin/twin_db_parser.dart';
import 'package:sqlite3/sqlite3.dart';

Uint8List _sqlite(void Function(Database db) build) {
  final dir = Directory.systemTemp.createTempSync('t');
  final path = '${dir.path}/x.db';
  final db = sqlite3.open(path);
  build(db);
  db.dispose();
  final b = File(path).readAsBytesSync();
  dir.deleteSync(recursive: true);
  return b;
}

Uint8List _twin() => _sqlite((db) {
      db.execute(
          'CREATE TABLE satellite_table (id INTEGER PRIMARY KEY, disp_order int, name varchar(64), angle int, sat_dir char)');
      db.execute(
          'CREATE TABLE satellite_transponder_table (id INTEGER PRIMARY KEY, sat_id int, freq int, sym_rate int, pol char)');
      db.execute('CREATE TABLE program_table (id INTEGER PRIMARY KEY, tp_id int, service_id int, name varchar(64), '
          'vid_pid int, pcr_pid int, pmt_pid int, tv_type char, disp_order int)');
      db.execute('CREATE TABLE fav_prog_table (id INTEGER PRIMARY KEY, prog_id int, fav_group_id int)');
      db.execute('CREATE TABLE audio_table (id INTEGER PRIMARY KEY, prog_id int)');
      db.execute("INSERT INTO satellite_table VALUES (339, 1, 'Nilesat', 70, '1')");
      db.execute("INSERT INTO satellite_transponder_table VALUES (8370, 339, 10834, 27500, '1')");
      db.execute("INSERT INTO satellite_transponder_table VALUES (8371, 339, 10815, 27500, '0')");
      final rows = [
        (2, 8370, 101, 'Al Jazeera', '0', 2),
        (3, 8371, 102, 'MBC 1', '0', 3),
        (4, 8371, 103, 'Nogoum FM', '1', 4),
        (5, 8370, 104, 'CBC', '0', 7),
      ];
      for (final r in rows) {
        db.execute(
            'INSERT INTO program_table VALUES (?, ?, ?, ?, 0, 0, 0, ?, ?)', [r.$1, r.$2, r.$3, r.$4, r.$5, r.$6]);
        db.execute('INSERT INTO fav_prog_table (prog_id, fav_group_id) VALUES (?, 1)', [r.$1]);
        db.execute('INSERT INTO audio_table (prog_id) VALUES (?)', [r.$1]);
      }
    });

List<Map<String, Object?>> _rows(Uint8List file, String sql) {
  final out = <Map<String, Object?>>[];
  withSqliteBytes(file, (db) {
    for (final r in db.select(sql)) {
      out.add(Map.of(r));
    }
  });
  return out;
}

const _hisi = '''<?xml version="1.0" encoding="UTF-8"?>
<LIST>
<satellite>
<sat name="Nilesat" angle="7.0W" LNB="9750" >
<TP freq="11747" symbolrate="27500" polar="H" />
</sat>
</satellite>
<dvbs_video_list>
<channel name="Al Jazeera" HD="0" service_id="101" fav="0" video="100" audio="101" angel="7.0W" freq="11747" symbolrate="27500" polar="H" />
<channel name="MBC &amp; Co" HD="0" service_id="102" fav="0" video="200" audio="201" angel="7.0W" freq="11785" symbolrate="27500" polar="V" />
</dvbs_video_list>
<dvbs_radio_list>
<channel name="Nogoum FM" HD="0" service_id="103" fav="0" video="0" audio="301" angel="7.0W" freq="11747" symbolrate="27500" polar="H" />
</dvbs_radio_list>
</LIST>
''';

String _lgItem(String name, int number) {
  final (enc, len) = LgTllParser.swapEncode(name);
  return '<ITEM><prNum>$number</prNum><vchName>$enc</vchName><lengthOfVchName>$len</lengthOfVchName>'
      '<isInvisable>0</isInvisable></ITEM>\n';
}

void main() {
  group('Twin .db', () {
    final parser = TwinDbParser();

    test('reads programs, transponders and satellites', () {
      final file = _twin();
      expect(parser.canParse(file), isTrue);
      final db = parser.parse(file, fileName: 'twin.db');
      expect(db.tvChannels.map((c) => c.name), ['Al Jazeera', 'MBC 1', 'CBC']);
      expect(db.radioChannels.single.name, 'Nogoum FM');
      expect(db.satellites.single.orbitalPosition, -7.0);
      expect(db.findTransponder(8370)!.polarity, Polarity.vertical);
      expect(db.satelliteOfChannel(db.tvChannels.first)?.name, 'Nilesat');
      expect(parser.export(db), file, reason: 'no edits = original bytes');
    });

    test('rename, reorder and delete edit only those rows', () {
      final db = parser.parse(_twin(), fileName: 'twin.db');
      db.tvChannels.first.name = 'الجزيرة';
      final cbc = db.tvChannels.removeAt(2);
      db.tvChannels.insert(0, cbc);
      db.removeChannels({db.tvChannels[2]}); // MBC 1
      final out = parser.export(db);
      final again = parser.parse(out, fileName: 'twin.db');
      expect(again.tvChannels.map((c) => c.name), ['CBC', 'الجزيرة']);
      expect(again.radioChannels.single.name, 'Nogoum FM');
      expect(_rows(out, 'SELECT count(*) AS n FROM fav_prog_table WHERE prog_id = 3').single['n'], 0);
      expect(_rows(out, 'SELECT count(*) AS n FROM audio_table').single['n'], 3);
      // Same display numbers, new order.
      expect(
          _rows(out, "SELECT disp_order FROM program_table WHERE tv_type = '0' ORDER BY disp_order")
              .map((r) => r['disp_order']),
          [2, 7]);
    });
  });

  group('HiSilicon channel_list.xml', () {
    final parser = HisiliconXmlParser();
    final file = Uint8List.fromList(utf8.encode(_hisi));

    test('reads and writes back unchanged', () {
      expect(parser.canParse(file), isTrue);
      final db = parser.parse(file, fileName: 'channel_list.xml');
      expect(db.tvChannels.map((c) => c.name), ['Al Jazeera', 'MBC & Co']);
      expect(db.radioChannels.single.sid, 103);
      expect(db.satellites.single.orbitalPosition, -7.0);
      expect(db.transponders.map((t) => t.frequencyMhz), [11747, 11785]);
      expect(db.satelliteOfChannel(db.tvChannels[1])?.name, 'Nilesat');
      expect(parser.export(db), file);
    });

    test('rename and reorder touch only the channel lines', () {
      final db = parser.parse(file, fileName: 'channel_list.xml');
      db.tvChannels.first.name = 'الجزيرة "مباشر"';
      db.tvChannels.add(db.tvChannels.removeAt(0));
      db.satellites.single.name = 'نايل سات';
      final out = utf8.decode(parser.export(db));
      expect(out, contains('<channel name="الجزيرة &quot;مباشر&quot;" HD="0" service_id="101"'));
      expect(out.indexOf('MBC &amp; Co'), lessThan(out.indexOf('service_id="101"')));
      expect(out, contains('<sat name="نايل سات" angle="7.0W" LNB="9750" >'));
      final again = parser.parse(Uint8List.fromList(utf8.encode(out)), fileName: 'x');
      expect(again.tvChannels.map((c) => c.name), ['MBC & Co', 'الجزيرة "مباشر"']);
    });
  });

  group('LG TLL', () {
    final parser = LgTllParser();
    final xml = '<TLLDATA><ModelInfo><ModelName>42LB</ModelName></ModelInfo><CHANNEL><DTV>\n'
        '${_lgItem('Al Jazeera', 1)}${_lgItem('MBC 1', 2)}${_lgItem('Nogoum FM', 0x4001)}'
        '</DTV></CHANNEL></TLLDATA>';
    final file = Uint8List.fromList(utf8.encode(xml));

    test('decodes byte-swapped names and keeps the file when unchanged', () {
      expect(parser.canParse(file), isTrue);
      final db = parser.parse(file, fileName: 'GlobalClone00001.TLL');
      expect(db.tvChannels.map((c) => c.name), ['Al Jazeera', 'MBC 1']);
      expect(db.radioChannels.single.name, 'Nogoum FM');
      expect(parser.export(db), file);
    });

    test('Arabic rename and move renumber the list', () {
      final db = parser.parse(file, fileName: 'x.TLL');
      db.tvChannels.first.name = 'الجزيرة';
      db.tvChannels.add(db.tvChannels.removeAt(0));
      final out = parser.export(db);
      final again = parser.parse(out, fileName: 'x.TLL');
      expect(again.tvChannels.map((c) => c.name), ['MBC 1', 'الجزيرة']);
      expect(again.tvChannels.map((c) => c.extraJson!['number']), [1, 2]);
      expect(again.radioChannels.single.extraJson!['number'], 0x4001);
    });
  });

  group('Samsung zip', () {
    final parser = SamsungZipParser();
    String swapped(String s) => String.fromCharCodes([for (final u in s.codeUnits) ((u & 0xFF) << 8) | (u >> 8)]);
    Uint8List zip() {
      final dvbs = _sqlite((db) {
        db.execute(
            'CREATE TABLE SRV (srvId INTEGER PRIMARY KEY, srvName TEXT, srvType INT, major INT, chId INT, hidden INT)');
        db.execute('CREATE TABLE CHNL (chId INTEGER PRIMARY KEY, freq INT, sr INT, pol INT)');
        db.execute('CREATE TABLE SRV_FAV (srvId INT, fav INT)');
        db.execute('INSERT INTO CHNL VALUES (1, 11747000, 27500, 1)');
        for (final r in [(1, 'Al Jazeera', 1, 1), (2, 'MBC 1', 1, 2), (3, 'Nogoum FM', 2, 1)]) {
          db.execute('INSERT INTO SRV VALUES (?, ?, ?, ?, 1, 0)', [r.$1, swapped(r.$2), r.$3, r.$4]);
          db.execute('INSERT INTO SRV_FAV VALUES (?, 1)', [r.$1]);
        }
      });
      final a = Archive()
        ..addFile(ArchiveFile.bytes('dvbs', dvbs))
        ..addFile(ArchiveFile.string('cloned_info', 'x'));
      return ZipEncoder().encodeBytes(a);
    }

    test('reads services and edits them', () {
      final file = zip();
      expect(parser.canParse(file), isTrue);
      final db = parser.parse(file, fileName: 'Channel_list_T.zip');
      expect(db.tvChannels.map((c) => c.name), ['Al Jazeera', 'MBC 1']);
      expect(db.radioChannels.single.name, 'Nogoum FM');
      expect(db.transponders.single.frequencyMhz, 11747);
      expect(parser.export(db), file);

      db.tvChannels.first.name = 'الجزيرة';
      db.removeChannels({db.tvChannels[1]});
      final out = parser.export(db);
      final again = parser.parse(out, fileName: 'x.zip');
      expect(again.tvChannels.map((c) => c.name), ['الجزيرة']);
      expect(ZipDecoder().decodeBytes(out).files.map((f) => f.name), containsAll(['dvbs', 'cloned_info']));
      expect(_rows(SamsungZipParser.dvbs(out)!, 'SELECT count(*) AS n FROM SRV_FAV').single['n'], 2);
    });
  });

  group('file check', () {
    test('names supported and unsupported files by content', () {
      expect(inspectFile(Uint8List.fromList(utf8.encode(_hisi))).supported, isTrue);
      expect(inspectFile(_twin()).title, 'Twin (.db)');
      expect(inspectFile(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0])).title, 'صورة');
      expect(inspectFile(Uint8List.fromList([...'Rar!'.codeUnits, 1, 2, 3, 4, 5])).title, 'ملف مضغوط');
      expect(inspectFile(Uint8List.fromList([0xAA, 0x55, 0xAA, 0x55, 0, 0, 0, 0])).supported, isFalse);
      expect(inspectFile(Uint8List(4)).supported, isFalse);
    });
  });
}
