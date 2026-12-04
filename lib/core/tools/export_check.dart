import 'dart:typed_data';

import '../models/receiver_database.dart';

/// Result of reading an exported file back with its own parser.
class ExportCheck {
  /// Problems that make the file unsafe to load (it does not parse, or
  /// channels went missing).
  final List<String> errors;

  /// Differences worth a look (a name the format could not store exactly).
  final List<String> warnings;
  final int tv;
  final int radio;
  final int satellites;
  final int transponders;

  const ExportCheck({
    required this.errors,
    required this.warnings,
    this.tv = 0,
    this.radio = 0,
    this.satellites = 0,
    this.transponders = 0,
  });

  bool get ok => errors.isEmpty;

  /// Parses [bytes] with [plugin] and compares it with [db], the list the
  /// user edited.
  static ExportCheck run(ReceiverFormatPlugin plugin, ReceiverDatabase db, Uint8List bytes) {
    final errors = <String>[];
    final warnings = <String>[];
    if (!plugin.canParse(bytes)) {
      return const ExportCheck(errors: ['الملف الناتج مش بيتعرف عليه كملف من نفس النوع'], warnings: []);
    }
    final ReceiverDatabase back;
    try {
      back = plugin.parse(bytes, fileName: db.sourceFileName);
    } catch (e) {
      return ExportCheck(errors: ['الملف الناتج ما اتقراش: $e'], warnings: const []);
    }
    void count(String what, int want, int got) {
      if (want != got) errors.add('$what: المفروض $want ولقينا $got');
    }

    count('قنوات التلفزيون', db.tvChannels.length, back.tvChannels.length);
    count('قنوات الراديو', db.radioChannels.length, back.radioChannels.length);
    count('الأقمار', db.satellites.length, back.satellites.length);
    count('الترددات', db.transponders.length, back.transponders.length);

    void names(List<Channel> want, List<Channel> got) {
      for (var i = 0; i < want.length && i < got.length; i++) {
        final a = want[i].name.trimRight(), b = got[i].name.trimRight();
        if (a != b && warnings.length < 20) warnings.add('«$a» اتكتب «$b»');
        if (want[i].hidden != null && want[i].hidden != got[i].hidden && errors.length < 20) {
          errors.add('إخفاء القناة «$a» ماتكتبش');
        }
        if (want[i].sid != got[i].sid && errors.length < 20) {
          errors.add('القناة رقم ${i + 1} («$a») مش في مكانها');
        }
      }
    }

    if (errors.isEmpty) {
      names(db.tvChannels, back.tvChannels);
      names(db.radioChannels, back.radioChannels);
    }
    return ExportCheck(
      errors: errors,
      warnings: warnings,
      tv: back.tvChannels.length,
      radio: back.radioChannels.length,
      satellites: back.satellites.length,
      transponders: back.transponders.length,
    );
  }
}
