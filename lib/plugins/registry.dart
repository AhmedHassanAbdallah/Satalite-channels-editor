import 'dart:convert';
import 'dart:typed_data';

import '../core/models/receiver_database.dart';
import 'chmax/chmax_chl_parser.dart';
import 'enigma2/lamedb_reader.dart';
import 'gx/gx_sdx_parser.dart';
import 'hisilicon/hisilicon_xml_parser.dart';
import 'sqlite_bytes.dart';
import 'sunplus/sunplus_db15s_parser.dart';
import 'sunplus/sunplus_sipdb_parser.dart';
import 'tv/lg_tll_parser.dart';
import 'tv/samsung_zip_parser.dart';
import 'twin/twin_db_parser.dart';

/// Every file type the app opens, most specific first.
final List<ReceiverFormatPlugin> receiverPlugins = [
  SunplusDb15sParser(),
  SunplusSipdbParser(),
  GxSdxParser(),
  ChmaxChlParser(),
  HisiliconXmlParser(),
  TwinDbParser(),
  LgTllParser(),
  SamsungZipParser(),
];

ReceiverFormatPlugin? pluginForBytes(Uint8List bytes) {
  for (final p in receiverPlugins) {
    if (p.canParse(bytes)) return p;
  }
  return null;
}

ReceiverFormatPlugin? pluginById(String id) {
  for (final p in receiverPlugins) {
    if (p.formatId == id) return p;
  }
  return null;
}

/// Receiver families shown on the home screen.
class ReceiverFamily {
  final String title;
  final String subtitle;
  final String extensions;
  final bool experimental;

  const ReceiverFamily(this.title, this.subtitle, this.extensions, {this.experimental = false});
}

const List<ReceiverFamily> receiverFamilies = [
  ReceiverFamily('صن بلص Sunplus', 'داكي، فانيلا، مالتي ستريم، كومبو، NET، بلو منيو، 702', '.bin'),
  ReceiverFamily('المنيو الذهبي', 'Sunplus SIPDB', '.bin'),
  ReceiverFamily('جي إكس GX', 'GX6605 / H3–H10 / ساليك', '.sdx'),
  ReceiverFamily('CHMax', 'Qmax وساليك وأجهزة GX الحديثة', '.chl'),
  ReceiverFamily('هاي سليكون HiSilicon', 'channel_list.xml', '.xml'),
  ReceiverFamily('توين Twin', 'أجهزة توين أندرويد', '.db'),
  ReceiverFamily('شاشات LG', 'GlobalClone00001.TLL', '.TLL'),
  ReceiverFamily('شاشات Samsung', 'Channel_list_T….zip', '.zip'),
];

/// Result of checking a file's content (never its name alone).
class FileReport {
  final bool supported;
  final String title;
  final String detail;
  final ReceiverFormatPlugin? plugin;

  const FileReport(this.supported, this.title, this.detail, [this.plugin]);
}

bool _startsWith(Uint8List d, List<int> p) {
  if (d.length < p.length) return false;
  for (var i = 0; i < p.length; i++) {
    if (d[i] != p[i]) return false;
  }
  return true;
}

/// What a file is, by its content. Read-only.
FileReport inspectFile(Uint8List d) {
  if (d.length < 8) return const FileReport(false, 'ملف صغير جداً', 'الملف فاضي تقريباً، مش ملف قنوات.');
  final plugin = pluginForBytes(d);
  if (plugin != null) {
    try {
      final db = plugin.parse(d, fileName: 'check');
      return FileReport(
        true,
        plugin.displayName,
        '${db.formatLabel}\n${db.tvChannels.length} قناة تلفزيون • ${db.radioChannels.length} راديو • '
        '${db.satellites.length} قمر • ${db.transponders.length} تردد',
        plugin,
      );
    } catch (e) {
      final msg = e is FormatException ? e.message : '$e';
      return FileReport(false, plugin.displayName, 'النوع معروف لكن النسخة دي لسه مش مدعومة.\n$msg', plugin);
    }
  }
  final head = latin1.decode(d.sublist(0, d.length < 4096 ? d.length : 4096));
  if (_startsWith(d, 'db15'.codeUnits)) {
    return const FileReport(false, 'صن بلص Sunplus', 'ملف صن بلص بنسخة لسه مش مدعومة.');
  }
  if (_startsWith(d, [0x43, 0x44, 0x58, 0x00])) {
    return const FileReport(false, 'جي إكس GX', 'ملف GX بضغط مختلف لسه مش مدعوم.');
  }
  if (isSqlite(d)) {
    return const FileReport(false, 'قاعدة بيانات SQLite', 'قاعدة بيانات مش معروفة (مش توين).');
  }
  if (head.contains('GxLoader')) {
    return const FileReport(
        false, 'نسخة فلاش كاملة لجهاز GX', 'ده سوفتوير الجهاز كله مش القنوات بس. ماتستخدمهوش كتحديث قنوات.');
  }
  if (_startsWith(d, [0xAA, 0x55, 0xAA, 0x55])) {
    return const FileReport(false, 'نسخة فلاش كاملة', 'غالباً نسخة كاملة من الجهاز مش القنوات بس.');
  }
  if (Enigma2Lamedb.looksLike(d)) {
    final db = Enigma2Lamedb.parse(d);
    return FileReport(
        false,
        Enigma2Lamedb.label,
        'ملف قنوات Enigma2${db == null ? '' : ' فيه ${db.tvChannels.length} قناة و${db.radioChannels.length} راديو'}. '
        'التطبيق مش بيعدّله، لكن تقدر تنقل قنواته لملف رسيفرك: افتح ملف رسيفرك (صن بلص أو تشيماكس)، '
        'ومن «الأدوات» اختار «دمج أو تحويل ملف تاني».');
  }
  if (_startsWith(d, 'DB_0'.codeUnits)) {
    return const FileReport(false, 'ستارنت (كاريوكي)', 'شكل معروف لكنه لسه مش مدعوم.');
  }
  if (_startsWith(d, 'Rar!'.codeUnits) ||
      _startsWith(d, [0x50, 0x4B, 0x03, 0x04]) ||
      _startsWith(d, [0x37, 0x7A, 0xBC, 0xAF])) {
    return const FileReport(false, 'ملف مضغوط', 'فك الضغط الأول واختار ملف القنوات اللي جواه.');
  }
  if (_startsWith(d, [0xFF, 0xD8]) || _startsWith(d, [0x89, 0x50, 0x4E, 0x47])) {
    return const FileReport(false, 'صورة', 'ده ملف صورة، مش ملف قنوات.');
  }
  return const FileReport(false, 'نوع غير معروف', 'مقدرناش نعرف نوع الملف من محتواه. اسم الملف لوحده مش كفاية.');
}
