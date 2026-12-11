import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/arabize/arabizer.dart';
import '../core/categories/channel_categories.dart';
import '../core/cleaner/channel_cleaner.dart';
import '../core/codecs/arabic_codecs.dart';
import '../core/data/app_data_service.dart';
import '../core/engine/list_matcher.dart';
import '../core/engine/master_list_import.dart';
import '../core/library/file_library.dart';
import '../core/merge/channel_merger.dart';
import '../core/models/receiver_database.dart';
import '../core/names/name_styler.dart';
import '../core/satellites/satellite_groups.dart';
import '../core/settings/app_settings.dart';
import '../core/storage/master_list_repository.dart';
import '../core/sync/cloud_frequency_sync.dart';
import '../core/sync/missing_channels.dart';
import '../core/tools/export_check.dart';
import '../core/tools/learned_names.dart';
import '../core/tools/list_tools.dart';
import '../core/tools/monthly_update.dart';
import '../plugins/enigma2/lamedb_reader.dart';
import '../plugins/registry.dart';
import 'arabize_screen.dart';
import 'channel_avatar.dart';
import 'cleaner_screen.dart';
import 'editor_tools.dart';
import 'file_opener.dart';
import 'kingofsat_screen.dart';
import 'master_list_screen.dart';
import 'online_data_screen.dart';
import 'receiver_preview_screen.dart';
import 'satellites_screen.dart';
import 'theme.dart';
import 'transponders_screen.dart';
import 'widgets.dart';

/// Channel names, favourites and list order before a tool ran (for undo).
class _Snapshot {
  final List<Channel> tv;
  final List<Channel> radio;
  final Map<Channel, String> names;
  final Map<Channel, int?> favorites;
  final Map<Channel, bool?> hidden;

  /// Transponders added afterwards (by a merge) are dropped again.
  final int transponders;

  _Snapshot(ReceiverDatabase db)
      : transponders = db.transponders.length,
        tv = [...db.tvChannels],
        radio = [...db.radioChannels],
        names = {for (final c in db.allChannels) c: c.name},
        favorites = {for (final c in db.allChannels) c: c.favoriteMask},
        hidden = {for (final c in db.allChannels) c: c.hidden};

  void restore(ReceiverDatabase db) {
    db.tvChannels
      ..clear()
      ..addAll(tv);
    db.radioChannels
      ..clear()
      ..addAll(radio);
    names.forEach((c, n) => c.name = n);
    favorites.forEach((c, f) => c.favoriteMask = f);
    hidden.forEach((c, h) => c.hidden = h);
    if (db.transponders.length > transponders) db.transponders.removeRange(transponders, db.transponders.length);
  }
}

class ChannelEditorScreen extends StatefulWidget {
  final ReceiverFormatPlugin plugin;
  final ReceiverDatabase db;

  /// Tool started as soon as the editor opens (the "merge files" shortcut).
  final EditorTool? initialTool;

  const ChannelEditorScreen({super.key, required this.plugin, required this.db, this.initialTool});

  @override
  State<ChannelEditorScreen> createState() => _ChannelEditorScreenState();
}

class _ChannelEditorScreenState extends State<ChannelEditorScreen> {
  ReceiverFormatPlugin get _plugin => widget.plugin;
  ReceiverDatabase get _db => widget.db;

  bool _dirty = false;
  late bool _showRadio = _db.tvChannels.isEmpty && _db.radioChannels.isNotEmpty;

  /// Satellite group key; null = all satellites.
  String? _groupFilter;
  String _query = '';
  final _searchCtrl = TextEditingController();

  /// Satellites on one dish position shown as one (Nilesat + Eutelsat 8W).
  late SatelliteGrouping _grouping = SatelliteGrouping.build(_db);
  List<CloudTransponder> _nilesat = const [];

  /// Channels picked for a group move/delete (current TV or radio list).
  final Set<Channel> _selected = {};
  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _loadNilesat();
    LogoStore.ensureLoaded();
    final tool = widget.initialTool;
    if (tool != null) WidgetsBinding.instance.addPostFrameCallback((_) => _runTool(tool));
  }

  /// Nilesat frequencies help recognise Nilesat satellites with odd names.
  Future<void> _loadNilesat() async {
    try {
      final feed = await AppDataService.loadNilesatFeed();
      if (!mounted) return;
      setState(() {
        _nilesat = feed.transponders;
        _rebuildGrouping();
      });
    } catch (_) {
      // Grouping still works from satellite names.
    }
  }

  void _rebuildGrouping() {
    _grouping = SatelliteGrouping.build(_db, nilesat: _nilesat);
    if (!_grouping.groups.any((g) => g.key == _groupFilter)) _groupFilter = null;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Channel> get _list => _showRadio ? _db.radioChannels : _db.tvChannels;

  /// Channels of the current list that pass the satellite filter and search.
  List<Channel> get _visible {
    final query = _query.trim().toLowerCase();
    return _list.where((c) {
      if (_groupFilter != null && _grouping.groupOf(c)?.key != _groupFilter) return false;
      return query.isEmpty || c.name.toLowerCase().contains(query);
    }).toList();
  }

  int get _nameLimit => math.min(AppSettings.maxNameLength, _plugin.maxNameChars);

  bool get _filtered => _groupFilter != null || _query.trim().isNotEmpty;

  // ---------------------------------------------------------------- file I/O

  Future<void> _exportFile() async {
    final db = _db;
    final name = await _askExportName(db.sourceFileName);
    if (name == null) return;
    try {
      final bytes = _plugin.export(db);
      final check = ExportCheck.run(_plugin, db, bytes);
      if ((!check.ok || check.warnings.isNotEmpty) && mounted) {
        final go = await showExportCheck(context, check, saving: true);
        if (go != true) return;
      }
      final dir = Directory('${(await getTemporaryDirectory()).path}/export');
      await dir.create(recursive: true);
      final outFile = File('${dir.path}/$name');
      await outFile.writeAsBytes(bytes, flush: true);
      try {
        await FileLibrary.instance.save(
          name,
          bytes,
          formatLabel: db.formatLabel,
          tv: db.tvChannels.length,
          radio: db.radioChannels.length,
          kind: 'edited',
        );
        notifyLibraryChanged();
      } catch (_) {
        // The shared copy is what matters.
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(outFile.path)],
          text: 'ملف القنوات بعد التعديل (${db.formatLabel})',
        ),
      );
      setState(() => _dirty = false);
    } catch (e) {
      _snack('التصدير ما نجحش: $e');
    }
  }

  /// Asks for the exported file name (default: the original name).
  Future<String?> _askExportName(String original) async {
    final dot = original.lastIndexOf('.');
    final ext = dot > 0 ? original.substring(dot) : '';
    final ctrl = TextEditingController(text: original);
    ctrl.selection = TextSelection(baseOffset: 0, extentOffset: dot > 0 ? dot : original.length);
    String? error;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void submit() {
            var name = ctrl.text.trim();
            if (name.isEmpty) {
              setLocal(() => error = 'اكتب اسم للملف');
              return;
            }
            if (RegExp(r'[\\/:*?"<>|]').hasMatch(name)) {
              setLocal(() => error = r'الاسم مايكونش فيه \ / : * ? " < > |');
              return;
            }
            if (ext.isNotEmpty && !name.toLowerCase().endsWith(ext.toLowerCase())) name += ext;
            Navigator.pop(ctx, name);
          }

          return AlertDialog(
            icon: const Icon(Icons.ios_share_rounded, color: AppTheme.green, size: 36),
            title: const Text('اسم الملف الجديد'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    errorText: error,
                    suffixIcon: IconButton(
                      tooltip: 'الاسم الأصلي',
                      icon: const Icon(Icons.restore),
                      onPressed: () => setLocal(() {
                        ctrl.text = original;
                        error = null;
                      }),
                    ),
                  ),
                  onChanged: (_) {
                    if (error != null) setLocal(() => error = null);
                  },
                  onSubmitted: (_) => submit(),
                ),
                const SizedBox(height: 10),
                Text(
                  'رسيفرات كتير مش بتقرا الملف غير باسمه الأصلي ($original)، '
                  'فلو غيّرت الاسم رجّعه قبل ما تحمّله على الرسيفر. '
                  'نسخة من الملف بتتحفظ كمان في «ملفاتي».',
                  style: TextStyle(color: Theme.of(ctx).hintColor, height: 1.5, fontSize: 13),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
              FilledButton(onPressed: submit, child: const Text('صدّر')),
            ],
          );
        },
      ),
    );
  }

  Future<bool> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: AppTheme.amber, size: 40),
        title: const Text('فيه تعديلات ما اتصدّرتش'),
        content: const Text('لو خرجت، التعديلات دي هتضيع.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ارجع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('اخرج')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _closeFile() async {
    if (_dirty && !await _confirmDiscard()) return;
    if (mounted) Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------ tools

  /// Runs [action] (returns a message, or null when nothing changed) and
  /// offers to undo it.
  bool _withUndo(String? Function() action) {
    final before = _Snapshot(_db);
    final wasDirty = _dirty;
    String? msg;
    setState(() {
      msg = action();
      if (msg != null) _dirty = true;
    });
    if (msg == null) return false;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(msg!),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'رجّع',
          onPressed: () => setState(() {
            before.restore(_db);
            _dirty = wasDirty;
          }),
        ),
      ));
    return true;
  }

  /// Puts [ordered] (a new order of the visible channels) back into the
  /// positions those channels hold; other channels do not move.
  void _writeVisible(List<Channel> visible, List<Channel> ordered) {
    final all = _list;
    final shown = visible.toSet();
    final slots = [
      for (var i = 0; i < all.length; i++)
        if (shown.contains(all[i])) i,
    ];
    for (var k = 0; k < slots.length; k++) {
      all[slots[k]] = ordered[k];
    }
  }

  Future<void> _runTool(EditorTool tool) async {
    switch (tool) {
      case EditorTool.arabize:
        return _openArabize();
      case EditorTool.elongate:
        return _styleNames(NameStyle.elongate);
      case EditorTool.removeElongation:
        return _styleNames(NameStyle.removeElongation);
      case EditorTool.cleanNames:
        return _styleNames(NameStyle.clean);
      case EditorTool.categories:
        return _sortByCategory();
      case EditorTool.masterOrder:
        return _importMasterList();
      case EditorTool.matchFile:
        return _matchFile();
      case EditorTool.satellites:
        return _openSatellites();
      case EditorTool.cleaner:
        return _openCleaner();
      case EditorTool.favorites:
        return _autoFavorites();
      case EditorTool.transponders:
        return _openTransponders();
      case EditorTool.masterList:
        return _openMasterList();
      case EditorTool.onlineData:
        return _openOnlineData();
      case EditorTool.sortByName:
        return _sortByName();
      case EditorTool.duplicates:
        return _deleteFound(
          ListTools.duplicates(_db, _visible),
          title: 'حذف القنوات المكرّرة',
          body: 'دي قنوات متكرّرة (نفس القناة على نفس التردد). هنسيب أول نسخة من كل قناة ونحذف الباقي.',
          none: 'مفيش قنوات مكرّرة 👌',
        );
      case EditorTool.scrambled:
        return _deleteFound(
          ListTools.scrambled(_visible),
          title: 'حذف القنوات المشفّرة',
          body: 'القنوات دي الملف بيقول إنها مشفّرة (محتاجة كارت أو اشتراك).',
          none: 'مفيش قنوات مشفّرة في القايمة دي.',
        );
      case EditorTool.clearFavorites:
        return _clearFavorites();
      case EditorTool.preview:
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ReceiverPreviewScreen(db: _db, maxNameChars: _plugin.maxNameChars, radio: _showRadio),
        ));
        return;
      case EditorTool.verifyExport:
        return _verifyOnly();
      case EditorTool.merge:
        return _mergeFile();
      case EditorTool.monthly:
        return _monthly();
      case EditorTool.kingOfSat:
        return _openKingOfSat();
    }
  }

  Future<void> _openToolsHub() async {
    final tool = await showToolsHub(
      context,
      favoritesSupported: _plugin is FavoriteGroupsFormat,
      scrambledKnown: ListTools.knowsScrambled(_db),
      mergeSupported: _plugin is ChannelMergingFormat,
    );
    if (tool != null && mounted) await _runTool(tool);
  }

  Future<void> _styleNames(NameStyle style) async {
    final visible = _visible;
    if (visible.isEmpty) return _snack('مفيش قنوات ظاهرة.');
    final sample = switch (style) {
      NameStyle.elongate => NameStyler.removeElongation(
          visible.map((c) => c.name).firstWhere(NameStyler.hasArabic, orElse: () => 'الجزيرة'),
        ),
      NameStyle.removeElongation =>
        visible.map((c) => c.name).firstWhere((n) => n.contains(NameStyler.tatweel), orElse: () => 'الجـــزيرة'),
      NameStyle.clean => visible.first.name,
    };
    final choice = await askNameStyle(
      context,
      style,
      count: visible.length,
      maxChars: _nameLimit,
      sample: sample,
    );
    if (choice == null || !mounted) return;
    final changed = _withUndo(() {
      final r = applyNameStyle(visible, style, target: choice.target, mode: choice.mode, maxChars: _nameLimit);
      return r.changed == 0 ? null : 'اتغيّر ${r.changed} اسم ✨';
    });
    if (!changed) _snack('مفيش أسماء محتاجة تتغيّر.');
  }

  Future<void> _sortByCategory() async {
    final visible = _visible;
    if (visible.isEmpty) return _snack('مفيش قنوات ظاهرة.');
    final order = await askCategoryOrder(context, visible);
    if (order == null || order.isEmpty || !mounted) return;
    final changed = _withUndo(() {
      final sorted = [...visible];
      final n = ChannelCategories.sort(sorted, order);
      _writeVisible(visible, sorted);
      return n == 0 ? null : 'اترتّبت $n قناة حسب النوع';
    });
    if (!changed) _snack('مالقيناش قنوات من الأنواع دي.');
  }

  void _sortByName() {
    final visible = _visible;
    if (visible.isEmpty) return _snack('مفيش قنوات ظاهرة.');
    final changed = _withUndo(() {
      final sorted = [...visible];
      final n = ListTools.sortByName(sorted);
      _writeVisible(visible, sorted);
      return n == 0 ? null : 'اترتّبت ${visible.length} قناة بالاسم 🔤';
    });
    if (!changed) _snack('القنوات مترتّبة بالاسم خلاص.');
  }

  /// Shows [found] for confirmation and removes them (undo from the message).
  Future<void> _deleteFound(
    List<Channel> found, {
    required String title,
    required String body,
    required String none,
  }) async {
    if (found.isEmpty) return _snack(none);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$body\n\nلقينا ${found.length} قناة${_filtered ? ' (من القنوات الظاهرة بس)' : ''}:'),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final c in found.take(200))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text('• ${c.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    if (found.length > 200) Text('و ${found.length - 200} كمان…'),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.rose),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('احذف ${found.length}'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _withUndo(() {
      final n = _db.removeChannels(found.toSet());
      _selected.clear();
      return 'اتحذف $n قناة';
    });
  }

  Future<void> _clearFavorites() async {
    final withFav = _db.allChannels.where((c) => (c.favoriteMask ?? 0) != 0).length;
    if (withFav == 0) return _snack('مفيش قنوات في المفضلة.');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.star_border_rounded, color: AppTheme.amber, size: 40),
        title: const Text('إلغاء كل المفضلات'),
        content: Text('هنشيل $withFav قناة من كل مجموعات المفضلة (القنوات نفسها مش هتتحذف).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('فضّي المفضلة')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _withUndo(() {
      final n = ListTools.clearFavorites(_db.allChannels);
      return n == 0 ? null : 'اتشالت $n قناة من المفضلة';
    });
  }

  /// Builds the file and reads it back, without saving anything.
  Future<void> _verifyOnly() async {
    try {
      final bytes = _plugin.export(_db);
      final check = ExportCheck.run(_plugin, _db, bytes);
      if (!mounted) return;
      await showExportCheck(context, check, saving: false);
    } catch (e) {
      _snack('ما قدرناش نجهّز الملف: $e');
    }
  }

  Future<void> _autoFavorites() async {
    final Object plugin = _plugin;
    if (plugin is! FavoriteGroupsFormat) return;
    final replace = await askFavorites(context, plugin.favoriteGroupNames);
    if (replace == null || !mounted) return;
    final changed = _withUndo(() {
      final n = assignFavoritesByCategory(_db.allChannels, replace: replace);
      return n == 0 ? null : 'اتحطت $n قناة في المفضلة ⭐';
    });
    if (!changed) _snack('المفضلة متظبطة خلاص.');
  }

  /// The saved monthly routine, step by step.
  Future<void> _monthly() async {
    final recipe = await MonthlyRecipe.load();
    final done = <MonthlyStep>{};
    while (mounted) {
      final step = await showMonthlySheet(
        context,
        recipe,
        maxChars: _nameLimit,
        canAddTransponders: _plugin is TransponderAddingFormat,
        done: done,
      );
      if (step == null || !mounted) return;
      switch (step) {
        case MonthlyStep.apply:
          ChannelNameDictionary? dict;
          ChannelCleaner? cleaner;
          try {
            dict = recipe.arabize ? await AppDataService.loadDictionary() : null;
          } catch (_) {}
          try {
            cleaner = recipe.removeTest || recipe.removeAdult ? await AppDataService.loadCleaner() : null;
          } catch (_) {}
          await LearnedNames.instance.ensureLoaded();
          if (!mounted) return;
          final changed = _withUndo(() {
            final r = MonthlyUpdate.apply(
              _db,
              recipe,
              maxChars: _nameLimit,
              dictionary: dict,
              cleaner: cleaner,
              learnedNames: LearnedNames.instance.map,
              grouping: _grouping,
            );
            _selected.clear();
            return r.changed ? r.describe() : null;
          });
          if (!changed) _snack('الملف ماكانش محتاج تغيير.');
          done.add(step);
        case MonthlyStep.transponders:
          await _openTransponders();
          done.add(step);
        case MonthlyStep.export:
          return _exportFile();
      }
    }
  }

  /// Adds the channels of another file of the same kind that this list
  /// does not have yet (at the end of the TV and radio lists).
  Future<void> _mergeFile() async {
    final Object plugin = _plugin;
    if (plugin is! ChannelMergingFormat) {
      return _snack('الدمج متاح لملفات صن بلص (db15) وتشيماكس بس.');
    }
    final picked = await pickChannelFile(context);
    if (picked == null || !mounted) return;
    final (name, bytes) = picked;
    ReceiverDatabase? other;
    try {
      if (_plugin.canParse(bytes)) other = _plugin.parse(bytes, fileName: name);
    } catch (_) {
      other = null;
    }
    final source = other;
    final blocker = source == null ? 'other type' : plugin.mergeBlocker(_db, source);
    if (blocker != null) {
      // Another type, or the same type with other record sizes: new records
      // made from this file's own channels.
      if (plugin is ChannelCreatingFormat) return _importOther(plugin as ChannelCreatingFormat, name, bytes);
      return _snack(source == null ? 'الملف ده مش من نفس نوع الملف المفتوح (${_db.formatLabel}).' : blocker);
    }
    if (source == null) return;
    MergeReport? report;
    final changed = _withUndo(() {
      report = ChannelMerger.merge(plugin, _db, source);
      _rebuildGrouping();
      return report!.added == 0 ? null : 'اتضاف ${report!.added} قناة من «$name»';
    });
    if (!mounted || report == null) return;
    final r = report!;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(changed ? Icons.merge_rounded : Icons.info_rounded,
            color: changed ? AppTheme.green : AppTheme.amber, size: 40),
        title: Text(changed ? 'اتدمج الملفين' : 'مفيش قنوات جديدة'),
        content: Text(
          '• اتضاف ${r.added} قناة في آخر القايمة (تلفزيون وراديو)\n'
          '• ${r.duplicates} قناة موجودة أصلاً فاتسابت\n'
          '${r.newTransponders > 0 ? '• اتضاف ${r.newTransponders} تردد جديد\n' : ''}'
          '${r.missingSatellites.isNotEmpty ? '• ${r.missingSatellites.values.fold(0, (a, b) => a + b)} قناة على أقمار مش موجودة في ملفك اتسابت: ${r.missingSatellites.keys.take(5).join('، ')}\n' : ''}'
          '\nالملف الأصلي ماتغيّرش، والقنوات المضافة اتنسخت بكل بياناتها. رتّبها بعدين من الأدوات، '
          'ولو مش عاجبك دوس «رجّع» في الرسالة اللي تحت.',
          style: const TextStyle(height: 1.6),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام'))],
      ),
    );
  }

  /// Channels of a file of another type (or of the same type with other
  /// record sizes), copied as new records of this file: only the missing
  /// ones, or the whole list in the other file's order (a conversion).
  Future<void> _importOther(ChannelCreatingFormat plugin, String name, Uint8List bytes) async {
    final ReceiverFormatPlugin? sourcePlugin = pluginForBytes(bytes);
    ReceiverDatabase? source;
    try {
      source = sourcePlugin?.parse(bytes, fileName: name) ?? Enigma2Lamedb.parse(bytes, fileName: name);
    } catch (_) {
      source = null;
    }
    if (source == null) {
      return _snack('الملف ده مش ملف قنوات التطبيق بيعرف يقراه.');
    }
    final Object describer = sourcePlugin ?? const Enigma2Lamedb();
    final sourceLabel = sourcePlugin?.displayName ?? Enigma2Lamedb.label;
    if (!mounted) return;
    final src = source;
    final replace = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.swap_horiz_rounded, size: 40, color: AppTheme.brand),
        title: const Text('ملف من نوع تاني'),
        content: Text(
          '«$name» ملف $sourceLabel فيه ${src.tvChannels.length} قناة و${src.radioChannels.length} راديو.\n\n'
          'القنوات بتتعمل في ملفك بنسخ قناة من قنواته هو، وبنكتب فيها التردد والـ SID والـ PIDs من الملف التاني. '
          'لو الرسيفر مالقاش صوت أو صورة لقناة، اعمل بحث على التردد بتاعها.',
          style: const TextStyle(height: 1.6),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ضيف الناقص بس')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حوّل القايمة كلها')),
        ],
      ),
    );
    if (replace == null || !mounted) return;
    final limit = _nameLimit;
    ConvertReport? report;
    final changed = _withUndo(() {
      final r = ChannelMerger.importChannels(plugin, _db, src,
          sourcePlugin: describer, replace: replace, maxNameChars: limit);
      report = r;
      _rebuildGrouping();
      if (r.added == 0 && r.removed == 0 && !(replace && r.kept > 0)) return null;
      return replace ? 'القايمة بقت زي «$name»' : 'اتضاف ${r.added} قناة من «$name»';
    });
    if (!mounted || report == null) return;
    final r = report!;
    final lost = r.missingSatellites.values.fold(0, (a, b) => a + b);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(changed ? Icons.check_circle_rounded : Icons.info_rounded,
            color: changed ? AppTheme.green : AppTheme.amber, size: 40),
        title: Text(changed ? (replace ? 'اتحوّلت القايمة' : 'اتضافت القنوات') : 'مفيش حاجة اتغيّرت'),
        content: Text(
          '${r.added > 0 ? '• اتعمل ${r.added} قناة جديدة\n' : ''}'
          '${r.kept > 0 ? '• ${r.kept} قناة كانت موجودة في ملفك${replace ? ' (خدت اسمها من الملف التاني)' : ' فاتسابت'}\n' : ''}'
          '${r.removed > 0 ? '• اتشال ${r.removed} قناة مش موجودة في الملف التاني\n' : ''}'
          '${r.newTransponders > 0 ? '• اتضاف ${r.newTransponders} تردد جديد\n' : ''}'
          '${lost > 0 ? '• $lost قناة على أقمار مش في ملفك اتسابت: ${r.missingSatellites.keys.take(5).join('، ')}\n' : ''}'
          '${r.refused > 0 ? '• ${r.refused} قناة ماتعملتش (ملفك مافيهوش قناة من نوعها ننسخ منها)\n' : ''}'
          '\nلو مش عاجبك دوس «رجّع» في الرسالة اللي تحت.',
          style: const TextStyle(height: 1.6),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام'))],
      ),
    );
  }

  /// Channels KingOfSat lists that the file lacks: added with their
  /// transponders (formats that take new channels), or only the
  /// transponders (the receiver's scan finds the channels).
  Future<void> _openKingOfSat() async {
    final pick = await Navigator.of(context).push<KingOfSatPick>(MaterialPageRoute(
      builder: (_) => KingOfSatScreen(db: _db, plugin: _plugin, grouping: _grouping),
    ));
    if (pick == null || !mounted) return;
    ChannelNameDictionary? dict;
    if (pick.arabic) {
      try {
        dict = await AppDataService.loadDictionary();
      } catch (_) {
        dict = null;
      }
      await LearnedNames.instance.ensureLoaded();
    }
    if (!mounted) return;
    final Object plugin = _plugin;
    final limit = _nameLimit;
    final arabizer = dict == null ? null : Arabizer(dict);
    MissingChannelsReport? report;
    _withUndo(() {
      if (plugin is ChannelCreatingFormat) {
        final r = MissingChannels.add(
          plugin,
          _db,
          pick.channels,
          pick.satellites,
          maxNameChars: limit,
          nameFor: arabizer == null
              ? null
              : (c) {
                  final plain = MissingChannels.plainName(c.name);
                  return arabizer.knownArabicName(plain, limit, learnedNames: LearnedNames.instance.map) ?? plain;
                },
        );
        report = r;
        _rebuildGrouping();
        if (r.added == 0 && r.newTransponders == 0) return null;
        return 'اتضاف ${r.added} قناة من KingOfSat${r.newTransponders > 0 ? ' و${r.newTransponders} تردد' : ''} في آخر القايمة'
            '${r.skipped > 0 ? ' • ${r.skipped} ماتضافتش (مفيش قناة من نوعها ننسخ منها)' : ''}';
      }
      if (plugin is TransponderAddingFormat) {
        final n = MissingChannels.addTransponders(plugin, _db, pick.channels, pick.satellites);
        _rebuildGrouping();
        return n == 0 ? null : 'اتضاف $n تردد. صدّر الملف واعمل بحث على الترددات دي في الرسيفر.';
      }
      return null;
    });
    final r = report;
    if (r != null && r.added == 0 && r.skipped > 0 && mounted) {
      _snack('القنوات ماتضافتش: الملف مافيهوش قناة من نوعها (تلفزيون/راديو) ننسخ منها.');
    }
  }

  Future<void> _matchFile() async {
    final picked = await pickChannelFile(context);
    if (picked == null || !mounted) return;
    final (name, bytes) = picked;
    final plugin = pluginForBytes(bytes);
    ReceiverDatabase? ref;
    try {
      ref = plugin?.parse(bytes, fileName: name);
    } catch (_) {
      ref = null;
    }
    if (ref == null) {
      if (mounted) await showFileReport(context, name, inspectFile(bytes));
      return;
    }
    final copyNames = await askMatchFile(context, ref);
    if (copyNames == null || !mounted) return;
    ChannelNameDictionary? dict;
    try {
      dict = await AppDataService.loadDictionary();
    } catch (_) {
      dict = null; // names still match by spelling
    }
    if (!mounted) return;
    final reference = ref;
    final changed = _withUndo(() {
      final r = ListMatcher(dictionary: dict).apply(_db, reference, copyNames: copyNames, maxNameChars: _nameLimit);
      if (r.matched == 0) return null;
      return 'اترتّبت ${r.matched} قناة${copyNames ? ' (${r.renamed} اسم جديد)' : ''} • ${r.unmatched} مالهاش مقابل';
    });
    if (!changed) _snack('مالقيناش قنوات مشتركة بين الملفين.');
  }

  Future<void> _openArabize() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ArabizeScreen(db: _db, formatMaxChars: _plugin.maxNameChars, grouping: _grouping),
    ));
    if (changed == true) {
      setState(() => _dirty = true);
      _snack('الأسماء اتعرّبت ✨ متنساش تصدّر الملف.');
    }
  }

  Future<void> _openCleaner() async {
    final before = _db.allChannels.length;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => CleanerScreen(db: _db),
    ));
    if (changed == true) {
      setState(() {
        _dirty = true;
        _selected.clear();
      });
      _snack('اتحذف ${before - _db.allChannels.length} قناة 🧹');
    }
  }

  Future<void> _openSatellites() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SatellitesScreen(db: _db, plugin: _plugin, nilesat: _nilesat),
    ));
    setState(() {
      if (changed == true) _dirty = true;
      _rebuildGrouping();
    });
  }

  Future<void> _openTransponders() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => TranspondersScreen(db: _db, plugin: _plugin, grouping: _grouping, nilesat: _nilesat),
    ));
    if (changed == true) setState(() => _dirty = true);
  }

  /// Puts the master list into the open file: after removing the file's
  /// other channels, or replacing the channels it shares with the list.
  Future<void> _importMasterList() async {
    final master = await MasterListRepository.loadAll();
    if (!mounted) return;
    if (master.isEmpty) {
      _snack('قائمتك الأساسية فاضية. افتح «قائمتي الأساسية» وجهّزها الأول.');
      return;
    }
    final radio = master.where((e) => e.isRadio).length;
    final sats = {
      for (final e in master)
        if ((e.satelliteName ?? '').isNotEmpty) e.satelliteName!
    };
    final bare = master.where((e) => e.satelliteName == null && e.satellitePosition == null).length;
    final replaceAll = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.playlist_add_check_rounded, size: 40, color: AppTheme.brand),
        title: const Text('استيراد قائمتي الأساسية'),
        content: SingleChildScrollView(
          child: Text(
            'قائمتك فيها ${master.length - radio} قناة${radio > 0 ? ' و$radio راديو' : ''}'
            '${sats.isNotEmpty ? ' على ${sats.length} قمر: ${sats.take(4).join('، ')}${sats.length > 4 ? '…' : ''}' : ''}.\n\n'
            '• «امسح الأول»: الملف هيبقى فيه قنوات قائمتك بس وبترتيبها. القنوات اللي في الملف أصلاً بتفضل ببياناتها وتاخد اسمها من قائمتك، والباقي بيتمسح.\n\n'
            '• «استبدل المتشابه»: قنوات قائمتك بتيجي الأول بترتيبها، وكل قناة في الملف ليها نفس البيانات (التردد والقطبية والـ SID) بتتبدل بيها، وباقي قنوات الملف بتفضل بعدها.\n\n'
            'القنوات والترددات والأقمار الناقصة بتتضاف لو نوع الملف بيسمح.'
            '${bare > 0 ? '\n\n$bare قناة في قائمتك مالهاش بيانات كاملة (اتضافت بإيدك أو قبل التحديث): دي بتتطابق مع الموجود بس.' : ''}',
            style: const TextStyle(height: 1.6),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('استبدل المتشابه')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('امسح الأول')),
        ],
      ),
    );
    if (replaceAll == null || !mounted) return;
    final limit = _nameLimit;
    ConvertReport? report;
    final changed = _withUndo(() {
      final r = MasterListImport.run(_plugin, _db, master, replaceAll: replaceAll, maxNameChars: limit);
      report = r;
      _rebuildGrouping();
      if (r.added == 0 && r.kept == 0 && r.newTransponders == 0 && r.newSatellites == 0) return null;
      return replaceAll ? 'الملف بقى زي قائمتك الأساسية' : 'قائمتك الأساسية اتحطت في أول الملف';
    });
    if (!mounted || report == null) return;
    final r = report!;
    final missing = Map.of(r.missingSatellites);
    final noData = missing.remove('?') ?? 0;
    final lost = missing.values.fold(0, (a, b) => a + b);
    final canCreate = _plugin is ChannelCreatingFormat;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(changed ? Icons.check_circle_rounded : Icons.info_rounded,
            color: changed ? AppTheme.green : AppTheme.amber, size: 40),
        title: Text(changed ? 'اتستوردت قائمتك' : 'مفيش حاجة اتغيّرت'),
        content: SingleChildScrollView(
          child: Text(
            '${r.kept > 0 ? '• ${r.kept} قناة كانت في الملف واتبدلت بقناة قائمتك (الاسم والترتيب)\n' : ''}'
            '${r.added > 0 ? '• اتعمل ${r.added} قناة جديدة\n' : ''}'
            '${r.removed > 0 ? '• اتمسح ${r.removed} قناة مش في قائمتك\n' : ''}'
            '${r.newSatellites > 0 ? '• اتضاف ${r.newSatellites} قمر جديد (راجع إعدادات الطبق والـ DiSEqC بتاعته في الرسيفر)\n' : ''}'
            '${r.newTransponders > 0 ? '• اتضاف ${r.newTransponders} تردد جديد\n' : ''}'
            '${lost > 0 ? '• $lost قناة على أقمار الملف ده مايقدرش ياخدها: ${missing.keys.take(5).join('، ')}\n' : ''}'
            '${noData > 0 ? '• $noData قناة مش في الملف ومالهاش بيانات كاملة في قائمتك، فماتعملتش. اعتمد قائمتك من ملف تاني عشان تتحفظ ببياناتها\n' : ''}'
            '${r.refused > 0 ? (canCreate ? '• ${r.refused} قناة ماتعملتش (الملف مافيهوش قناة من نوعها ننسخ منها)\n' : '• ${r.refused} قناة مش في الملف، ونوع الملف ده مايقبلش قنوات جديدة${r.newTransponders > 0 ? '. ترددها اتضاف، فاعمل بحث عليه في الرسيفر' : ''}\n') : ''}'
            '\nلو مش عاجبك دوس «رجّع» في الرسالة اللي تحت.',
            style: const TextStyle(height: 1.6),
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام'))],
      ),
    );
  }

  Future<void> _openMasterList() async {
    final import = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => MasterListScreen(currentReceiverDb: _db, plugin: _plugin),
    ));
    if (import == true && mounted) await _importMasterList();
  }

  Future<void> _openOnlineData() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OnlineDataScreen(db: _db),
    ));
  }

  // ----------------------------------------------------------- channel ops

  Future<void> _renameChannel(Channel ch) async {
    final controller = TextEditingController(text: ch.name);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اسم القناة'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: math.max(_nameLimit, ch.name.length),
          decoration: const InputDecoration(hintText: 'اكتب الاسم بالعربي أو الإنجليزي'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (updated != null && updated.isNotEmpty && updated != ch.name) {
      _learnRename(ch.name, updated);
      setState(() {
        ch.name = updated;
        _dirty = true;
      });
    }
  }

  /// The user's name becomes the first choice of auto-arabize, also for the
  /// names the dictionary would have given this channel.
  Future<void> _learnRename(String oldName, String newName) async {
    ChannelNameDictionary? dict;
    try {
      dict = await AppDataService.loadDictionary();
    } catch (_) {}
    LearnedNames.instance.learn(oldName, newName, dictionary: dict);
  }

  void _deleteChannel(Channel ch) {
    final list = _list;
    final index = list.indexOf(ch);
    setState(() {
      list.remove(ch);
      _dirty = true;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('اتحذفت «${ch.name}»'),
        action: SnackBarAction(
          label: 'رجّعها',
          onPressed: () => setState(() => list.insert(index.clamp(0, list.length), ch)),
        ),
      ));
  }

  void _moveChannel(Channel ch, int newIndex) {
    final list = _list;
    setState(() {
      list.remove(ch);
      list.insert(newIndex.clamp(0, list.length), ch);
      _dirty = true;
    });
  }

  Future<int?> _askNumber(String title, String hint, {String? helper}) {
    final ctrl = TextEditingController();
    return showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: hint, helperText: helper),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v.trim())),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text.trim())),
            child: const Text('انقل'),
          ),
        ],
      ),
    );
  }

  Future<void> _askMoveTo(Channel ch) async {
    final n = await _askNumber('انقل لرقم', 'من 1 لـ ${_list.length}');
    if (n != null && n > 0) _moveChannel(ch, n - 1);
  }

  void _channelActions(Channel ch) {
    final tp = _db.findTransponder(ch.tpId);
    final category = ChannelCategories.of(ch.name);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChannelAvatar(name: ch.name, size: 64, isRadio: ch.isRadio),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 2),
              child: Text(
                ch.name,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
            ),
            Text(
              [
                if (tp != null) '${tp.frequencyMhz} ${tp.polarityLabel} ${tp.symbolRate}',
                'SID ${ch.sid}',
                if (category != null) category.label,
              ].join('  •  '),
              style: TextStyle(color: Theme.of(ctx).hintColor),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.edit_rounded, color: AppTheme.brand),
              title: const Text('غيّر الاسم'),
              onTap: () {
                Navigator.pop(ctx);
                _renameChannel(ch);
              },
            ),
            ListTile(
              leading: const Icon(Icons.vertical_align_top_rounded, color: AppTheme.cyan),
              title: const Text('انقلها لأول القائمة'),
              onTap: () {
                Navigator.pop(ctx);
                _moveChannel(ch, 0);
              },
            ),
            ListTile(
              leading: const Icon(Icons.format_list_numbered_rounded, color: AppTheme.cyan),
              title: const Text('انقلها لرقم معيّن'),
              onTap: () {
                Navigator.pop(ctx);
                _askMoveTo(ch);
              },
            ),
            if (ch.hidden != null)
              ListTile(
                leading:
                    Icon(ch.hidden! ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: AppTheme.amber),
                title: Text(ch.hidden! ? 'أظهرها في قايمة الشاشة' : 'اخفيها من قايمة الشاشة'),
                subtitle: const Text('القناة بتفضل في الملف'),
                onTap: () {
                  Navigator.pop(ctx);
                  _withUndo(() {
                    ch.hidden = !ch.hidden!;
                    return ch.hidden! ? 'اتخفت «${ch.name}»' : 'ظهرت «${ch.name}»';
                  });
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: AppTheme.rose),
              title: const Text('احذفها'),
              onTap: () {
                Navigator.pop(ctx);
                _deleteChannel(ch);
              },
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------- multi-select

  void _toggleSelect(Channel ch) {
    setState(() => _selected.contains(ch) ? _selected.remove(ch) : _selected.add(ch));
  }

  /// Selected channels in their current list order.
  List<Channel> get _selectedInOrder => _list.where(_selected.contains).toList();

  /// Moves the selected channels together so the first one lands at
  /// [position] (0-based) of the list; their relative order is kept.
  void _moveSelected(int position) {
    final list = _list;
    final picked = _selectedInOrder;
    if (picked.isEmpty) return;
    setState(() {
      list.removeWhere(_selected.contains);
      list.insertAll(position.clamp(0, list.length), picked);
      _dirty = true;
      _selected.clear();
    });
    _snack('اتنقلت ${picked.length} قناة');
  }

  Future<void> _askMoveSelected() async {
    final count = _selected.length;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                'انقل $count قناة مع بعض',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.vertical_align_top_rounded, color: AppTheme.cyan),
              title: const Text('لأول القائمة'),
              onTap: () => Navigator.pop(ctx, 'top'),
            ),
            ListTile(
              leading: const Icon(Icons.vertical_align_bottom_rounded, color: AppTheme.cyan),
              title: const Text('لآخر القائمة'),
              onTap: () => Navigator.pop(ctx, 'end'),
            ),
            ListTile(
              leading: const Icon(Icons.format_list_numbered_rounded, color: AppTheme.cyan),
              title: const Text('لرقم معيّن'),
              onTap: () => Navigator.pop(ctx, 'number'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'top') return _moveSelected(0);
    if (choice == 'end') return _moveSelected(_list.length);
    final n = await _askNumber(
      'انقلهم لرقم',
      'من 1 لـ ${_list.length - count + 1}',
      helper: 'أول قناة مختارة هتبقى بالرقم ده والباقي وراها',
    );
    if (n != null && n > 0) _moveSelected(n - 1);
  }

  void _deleteSelected() {
    if (_selected.isEmpty) return;
    final before = _Snapshot(_db);
    late final int removed;
    setState(() {
      removed = _db.removeChannels({..._selected});
      _selected.clear();
      _dirty = true;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('اتحذف $removed قناة'),
        action: SnackBarAction(
          label: 'رجّعهم',
          onPressed: () => setState(() => before.restore(_db)),
        ),
      ));
  }

  void _snack(String msg) {
    if (mounted) showAppSnack(context, msg);
  }

  /// Drag-and-drop inside a filtered view: the visible channels swap places
  /// among the positions they already hold; other channels do not move.
  void _reorderVisible(List<Channel> visible, int oldIdx, int newIdx) {
    if (newIdx > oldIdx) newIdx -= 1;
    final moved = [...visible];
    moved.insert(newIdx, moved.removeAt(oldIdx));
    setState(() {
      _writeVisible(visible, moved);
      _dirty = true;
    });
  }

  // -------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty && !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selecting) {
          setState(() => _selected.clear());
        } else {
          _closeFile();
        }
      },
      child: Scaffold(
        body: SafeArea(bottom: false, child: _buildEditor()),
        floatingActionButton: _selecting
            ? null
            : FloatingActionButton.extended(
                onPressed: _openToolsHub,
                backgroundColor: AppTheme.brand,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text('الأدوات', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
        bottomNavigationBar: _selecting ? _buildSelectionBar() : null,
      ),
    );
  }

  Widget _buildEditor() {
    final db = _db;
    final visible = _visible;
    final all = _list;
    final position = {for (var i = 0; i < all.length; i++) all[i]: i};

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          pinned: true,
          leading: IconButton(
            tooltip: 'ارجع',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: _closeFile,
          ),
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(db.sourceFileName, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr),
              Text(
                db.formatLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  backgroundColor: _dirty ? AppTheme.green : null,
                ),
                onPressed: _exportFile,
                icon: const Icon(Icons.ios_share_rounded, size: 20),
                label: const Text('تصدير'),
              ),
            ),
          ],
        ),
        SliverToBoxAdapter(child: _buildHeader(db)),
        if (experimentalFormats.contains(_plugin.formatId))
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _Banner(
                icon: Icons.science_rounded,
                color: AppTheme.amber,
                text: 'دعم الشاشات تجريبي: جرّب الملف المتعدّل وخلّي معاك الأصلي قبل ما تحمّله.',
              ),
            ),
          ),
        SliverToBoxAdapter(child: _buildQuickTools()),
        SliverToBoxAdapter(child: _buildFilters(db)),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  Icon(all.isEmpty ? Icons.tv_off_rounded : Icons.search_off_rounded,
                      size: 56, color: Theme.of(context).hintColor),
                  const SizedBox(height: 10),
                  Text(
                    all.isEmpty ? 'مفيش قنوات هنا' : 'مفيش نتايج',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Theme.of(context).hintColor, fontSize: 16),
                  ),
                ],
              ),
            ),
          )
        else if (_selecting)
          SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (ctx, i) => _channelTile(visible[i], position[visible[i]]!, dragIndex: null),
          )
        else
          SliverReorderableList(
            itemCount: visible.length,
            onReorder: (oldIdx, newIdx) => _reorderVisible(visible, oldIdx, newIdx),
            itemBuilder: (ctx, i) => _channelTile(visible[i], position[visible[i]]!, dragIndex: i),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 110)),
      ],
    );
  }

  Widget _buildHeader(ReceiverDatabase db) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: GradientCard(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          children: [
            Row(
              children: [
                StatChip(icon: Icons.tv_rounded, value: '${db.tvChannels.length}', label: 'تلفزيون'),
                const SizedBox(width: 8),
                StatChip(icon: Icons.radio_rounded, value: '${db.radioChannels.length}', label: 'راديو'),
                const SizedBox(width: 8),
                StatChip(icon: Icons.satellite_alt_rounded, value: '${db.satellites.length}', label: 'أقمار'),
                const SizedBox(width: 8),
                StatChip(
                  icon: Icons.settings_input_antenna_rounded,
                  value: '${db.transponders.length}',
                  label: 'ترددات',
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: _dirty
                  ? Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        children: [
                          const Icon(Icons.edit_note_rounded, color: Colors.white, size: 20),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'فيه تعديلات لسه ما اتصدّرتش',
                              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: AppTheme.brand,
                              backgroundColor: Colors.white,
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            onPressed: _exportFile,
                            child: const Text('صدّر', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickTools() {
    return SizedBox(
      height: 122,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 12, 10, 0),
        children: [
          ToolTile(icon: Icons.translate_rounded, label: 'تعريب\nتلقائي', color: AppTheme.brand, onTap: _openArabize),
          ToolTile(
              icon: Icons.category_rounded, label: 'ترتيب\nحسب النوع', color: AppTheme.amber, onTap: _sortByCategory),
          ToolTile(
            icon: Icons.format_textdirection_r_to_l_rounded,
            label: 'مطّ\nالأسماء',
            color: AppTheme.purple,
            onTap: () => _styleNames(NameStyle.elongate),
          ),
          ToolTile(
              icon: Icons.satellite_alt_rounded,
              label: 'الأقمار\nوترتيبها',
              color: AppTheme.cyan,
              onTap: _openSatellites),
          ToolTile(
              icon: Icons.cleaning_services_rounded,
              label: 'تنظيف\nالقنوات',
              color: AppTheme.rose,
              onTap: _openCleaner),
          ToolTile(
            icon: Icons.settings_input_antenna_rounded,
            label: 'ترددات\nناقصة',
            color: AppTheme.green,
            onTap: _openTransponders,
          ),
          ToolTile(
              icon: Icons.apps_rounded, label: 'كل\nالأدوات', color: const Color(0xFF4F46E5), onTap: _openToolsHub),
        ],
      ),
    );
  }

  Widget _buildFilters(ReceiverDatabase db) {
    final counts = <SatelliteGroup, int>{};
    for (final c in _list) {
      final g = _grouping.groupOf(c);
      if (g != null) counts[g] = (counts[g] ?? 0) + 1;
    }
    final satChips = <(SatelliteGroup, int)>[
      for (final g in _grouping.groups)
        if ((counts[g] ?? 0) > 0) (g, counts[g]!),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.tv_rounded),
                label: Text('تلفزيون (${db.tvChannels.length})'),
              ),
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.radio_rounded),
                label: Text('راديو (${db.radioChannels.length})'),
              ),
            ],
            selected: {_showRadio},
            onSelectionChanged: (s) => setState(() {
              _showRadio = s.first;
              _groupFilter = null;
              _selected.clear();
            }),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'دوّر على قناة...',
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () => setState(() {
                        _searchCtrl.clear();
                        _query = '';
                      }),
                    ),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          if (satChips.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: const Text('كل الأقمار'),
                      selected: _groupFilter == null,
                      onSelected: (_) => setState(() => _groupFilter = null),
                    ),
                  ),
                  for (final (g, n) in satChips)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text('${g.label} ($n)'),
                        tooltip: g.membersLabel,
                        selected: _groupFilter == g.key,
                        onSelected: (_) => setState(() => _groupFilter = g.key),
                      ),
                    ),
                ],
              ),
            ),
          ],
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _selecting
                  ? 'دوس على القنوات علشان تختار أكتر، وبعدين انقلهم أو احذفهم من تحت.'
                  : _filtered
                      ? 'الأدوات بتشتغل على القنوات الظاهرة بس • اسحب من النقط علشان ترتّب.'
                      : 'اسحب من النقط علشان ترتّب • دوسة طويلة علشان تختار كذا قناة مع بعض.',
              style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionBar() {
    final visible = _visible;
    final allVisibleSelected = visible.isNotEmpty && visible.every(_selected.contains);
    return Material(
      elevation: 12,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SafeArea(
        minimum: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          children: [
            IconButton(
              tooltip: 'إلغاء التحديد',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => setState(_selected.clear),
            ),
            Expanded(
              child: Text(
                '${_selected.length} متحدّدة',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            IconButton(
              tooltip: allVisibleSelected ? 'شيل تحديد الكل' : 'حدّد كل اللي ظاهر',
              icon: Icon(allVisibleSelected ? Icons.deselect_rounded : Icons.select_all_rounded),
              onPressed: () => setState(() {
                allVisibleSelected ? _selected.removeAll(visible) : _selected.addAll(visible);
              }),
            ),
            const SizedBox(width: 4),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
              onPressed: _askMoveSelected,
              icon: const Icon(Icons.open_with_rounded, size: 20),
              label: const Text('انقل'),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 42),
                backgroundColor: AppTheme.rose,
              ),
              onPressed: _deleteSelected,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              label: const Text('احذف'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _channelTile(Channel ch, int index, {required int? dragIndex}) {
    final db = _db;
    final tp = db.findTransponder(ch.tpId);
    final sat = db.satelliteOfChannel(ch);
    final details = [
      if (tp != null) '${tp.frequencyMhz} ${tp.polarityLabel} ${tp.symbolRate}',
      if (sat != null && db.satellites.length > 1) sat.name,
    ].join('  •  ');
    final isArabic = containsArabic(ch.name);
    final selected = _selected.contains(ch);
    final scheme = Theme.of(context).colorScheme;
    final hint = Theme.of(context).hintColor;
    final fav = (ch.favoriteMask ?? 0) != 0;

    return Padding(
      key: ObjectKey(ch),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Card(
        color: selected ? scheme.primaryContainer : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _selecting ? _toggleSelect(ch) : _channelActions(ch),
          onLongPress: () => _toggleSelect(ch),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(6, 8, 4, 8),
            child: Row(
              children: [
                SizedBox(
                  width: 38,
                  child: Text(
                    '${index + 1}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: hint, fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ),
                ChannelAvatar(name: ch.name, selected: selected, isRadio: ch.isRadio),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              ch.name.isEmpty ? '(من غير اسم)' : ch.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                            ),
                          ),
                          if (fav)
                            const Padding(
                              padding: EdgeInsetsDirectional.only(start: 4),
                              child: Icon(Icons.star_rounded, size: 16, color: AppTheme.amber),
                            ),
                          if (ch.scrambled == true)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(start: 4),
                              child: Icon(Icons.lock_rounded, size: 14, color: hint),
                            ),
                          if (ch.hidden == true)
                            const Padding(
                              padding: EdgeInsetsDirectional.only(start: 4),
                              child: Icon(Icons.visibility_off_rounded, size: 16, color: AppTheme.rose),
                            ),
                        ],
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: hint, fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
                if (_selecting)
                  const SizedBox(width: 12)
                else if (dragIndex != null)
                  ReorderableDragStartListener(
                    index: dragIndex,
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Icon(Icons.drag_indicator_rounded),
                    ),
                  )
                else
                  const Icon(Icons.more_vert_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _Banner({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
        ],
      ),
    );
  }
}
