import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../arabize/arabizer.dart';
import '../cleaner/channel_cleaner.dart';
import '../models/receiver_database.dart';
import '../names/name_styler.dart';
import '../satellites/satellite_groups.dart';
import 'list_tools.dart';

enum MonthlySort { none, byName, bySatellite }

/// The user's monthly routine for a new channel file, saved for next month:
/// arabize, elongate, remove test/adult channels, then sort.
class MonthlyRecipe {
  bool arabize;
  bool elongate;
  int width;
  bool removeTest;
  bool removeAdult;
  MonthlySort sort;

  MonthlyRecipe({
    this.arabize = true,
    this.elongate = false,
    this.width = 16,
    this.removeTest = true,
    this.removeAdult = true,
    this.sort = MonthlySort.none,
  });

  static const _key = 'monthly_recipe';

  Map<String, Object> toJson() => {
        'arabize': arabize,
        'elongate': elongate,
        'width': width,
        'removeTest': removeTest,
        'removeAdult': removeAdult,
        'sort': sort.name,
      };

  factory MonthlyRecipe.fromJson(Map<String, dynamic> j) => MonthlyRecipe(
        arabize: j['arabize'] != false,
        elongate: j['elongate'] == true,
        width: (j['width'] as num?)?.toInt() ?? 16,
        removeTest: j['removeTest'] != false,
        removeAdult: j['removeAdult'] != false,
        sort: MonthlySort.values.firstWhere((s) => s.name == j['sort'], orElse: () => MonthlySort.none),
      );

  static Future<MonthlyRecipe> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      if (raw != null) return MonthlyRecipe.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {}
    return MonthlyRecipe();
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(toJson()));
    } catch (_) {}
  }
}

class MonthlyReport {
  final int arabized;
  final int removed;
  final int elongated;
  final int sorted;
  const MonthlyReport(this.arabized, this.removed, this.elongated, this.sorted);

  bool get changed => arabized + removed + elongated + sorted > 0;

  String describe() => [
        if (arabized > 0) '$arabized اسم اتعرّب',
        if (removed > 0) '$removed قناة اتحذفت',
        if (elongated > 0) '$elongated اسم اتمطّ',
        if (sorted > 0) 'القنوات اترتّبت',
      ].join(' • ');
}

class MonthlyUpdate {
  MonthlyUpdate._();

  /// Applies [r] to the whole list. Arabizing uses only names that are
  /// sure (the user's learned names and the dictionary), never guesses.
  static MonthlyReport apply(
    ReceiverDatabase db,
    MonthlyRecipe r, {
    required int maxChars,
    ChannelNameDictionary? dictionary,
    ChannelCleaner? cleaner,
    Map<String, String> learnedNames = const {},
    SatelliteGrouping? grouping,
  }) {
    var removed = 0;
    if (cleaner != null && (r.removeTest || r.removeAdult)) {
      final drop = {
        for (final c in cleaner.scan(db))
          if ((c.reason == CleanReason.test && r.removeTest) || (c.reason == CleanReason.adult && r.removeAdult))
            c.channel,
      };
      removed = db.removeChannels(drop);
    }

    var arabized = 0;
    if (r.arabize && dictionary != null) {
      final report = Arabizer(dictionary).propose(db: db, maxLength: maxChars, learnedNames: learnedNames);
      for (final p in report.proposals) {
        p.channel.name = p.newName;
        arabized++;
      }
    }

    var elongated = 0;
    if (r.elongate) {
      elongated = applyNameStyle(db.allChannels, NameStyle.elongate, target: r.width, maxChars: maxChars).changed;
    }

    var sorted = 0;
    switch (r.sort) {
      case MonthlySort.none:
        break;
      case MonthlySort.byName:
        sorted = ListTools.sortByName(db.tvChannels) + ListTools.sortByName(db.radioChannels);
      case MonthlySort.bySatellite:
        if (grouping != null) {
          final rank = {for (var i = 0; i < grouping.groups.length; i++) grouping.groups[i]: i};
          int rankOf(Channel c) => rank[grouping.groupOf(c)] ?? grouping.groups.length;
          for (final list in [db.tvChannels, db.radioChannels]) {
            final before = [...list];
            final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
            indexed.sort((a, b) {
              final c = rankOf(a.$2).compareTo(rankOf(b.$2));
              return c != 0 ? c : a.$1.compareTo(b.$1);
            });
            for (var i = 0; i < list.length; i++) {
              list[i] = indexed[i].$2;
              if (!identical(list[i], before[i])) sorted++;
            }
          }
        }
    }
    return MonthlyReport(arabized, removed, elongated, sorted);
  }
}
