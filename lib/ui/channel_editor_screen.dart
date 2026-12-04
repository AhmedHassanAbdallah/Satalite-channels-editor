import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/codecs/arabic_codecs.dart';
import '../core/data/app_data_service.dart';
import '../core/engine/master_list_engine.dart';
import '../core/models/receiver_database.dart';
import '../core/satellites/satellite_groups.dart';
import '../core/settings/app_settings.dart';
import '../core/storage/master_list_repository.dart';
import '../core/sync/cloud_frequency_sync.dart';
import '../plugins/chmax/chmax_chl_parser.dart';
import '../plugins/gx/gx_sdx_parser.dart';
import '../plugins/sunplus/sunplus_db15s_parser.dart';
import '../plugins/sunplus/sunplus_sipdb_parser.dart';
import 'arabize_screen.dart';
import 'cleaner_screen.dart';
import 'master_list_screen.dart';
import 'online_data_screen.dart';
import 'satellites_screen.dart';
import 'theme.dart';
import 'widgets.dart';

class ChannelEditorScreen extends StatefulWidget {
  /// Opens with this file already loaded (tests and previews).
  @visibleForTesting
  final (ReceiverFormatPlugin, ReceiverDatabase)? initialFile;

  const ChannelEditorScreen({super.key, this.initialFile});

  @override
  State<ChannelEditorScreen> createState() => _ChannelEditorScreenState();
}

class _ChannelEditorScreenState extends State<ChannelEditorScreen> {
  final List<ReceiverFormatPlugin> _plugins = [
    SunplusDb15sParser(),
    SunplusSipdbParser(),
    GxSdxParser(),
    ChmaxChlParser(),
  ];

  ReceiverFormatPlugin? _plugin;
  ReceiverDatabase? _db;
  bool _dirty = false;
  bool _showRadio = false;

  /// Satellite group key; null = all satellites.
  String? _groupFilter;
  String _query = '';
  final _searchCtrl = TextEditingController();

  /// Satellites on one dish position shown as one (Nilesat + Eutelsat 8W).
  SatelliteGrouping? _grouping;
  List<CloudTransponder> _nilesat = const [];

  /// Channels picked for a group move/delete (current TV or radio list).
  final Set<Channel> _selected = {};
  bool get _selecting => _selected.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final f = widget.initialFile;
    if (f != null) {
      _plugin = f.$1;
      _db = f.$2;
      _rebuildGrouping();
    }
    _loadNilesat();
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
    final db = _db;
    _grouping = db == null ? null : SatelliteGrouping.build(db, nilesat: _nilesat);
    if (_grouping != null && !_grouping!.groups.any((g) => g.key == _groupFilter)) {
      _groupFilter = null;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Channel> get _list => _showRadio ? (_db?.radioChannels ?? const []) : (_db?.tvChannels ?? const []);

  int get _nameLimit => math.min(AppSettings.maxNameLength, _plugin?.maxNameChars ?? 32);

  // ---------------------------------------------------------------- file I/O

  Future<void> _pickAndLoadFile() async {
    if (_dirty && !await _confirmDiscard()) return;
    final file = await FilePicker.pickFile();
    if (file == null) return;

    final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (e) {
      _snack('تعذر قراءة الملف: $e');
      return;
    }

    for (final plugin in _plugins) {
      if (!plugin.canParse(bytes)) continue;
      try {
        final parsed = plugin.parse(bytes, fileName: file.name);
        setState(() {
          _plugin = plugin;
          _db = parsed;
          _dirty = false;
          _showRadio = parsed.tvChannels.isEmpty && parsed.radioChannels.isNotEmpty;
          _groupFilter = null;
          _query = '';
          _searchCtrl.clear();
          _selected.clear();
          _rebuildGrouping();
        });
        _snack('تمام! ${parsed.formatLabel} • ${parsed.tvChannels.length} قناة تلفزيون');
      } catch (e) {
        _snack('الملف ده فيه مشكلة ومش قادرين نقراه: $e');
      }
      return;
    }
    _snack('نوع الملف ده مش مدعوم لسه.');
  }

  Future<void> _exportFile() async {
    final db = _db;
    final plugin = _plugin;
    if (db == null || plugin == null) return;
    final name = await _askExportName(db.sourceFileName);
    if (name == null) return;
    try {
      final bytes = plugin.export(db);
      final dir = Directory('${(await getTemporaryDirectory()).path}/export');
      await dir.create(recursive: true);
      final outFile = File('${dir.path}/$name');
      await outFile.writeAsBytes(bytes, flush: true);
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
            icon: const Icon(Icons.ios_share, color: AppTheme.green, size: 36),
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
                  'فلو غيّرت الاسم رجّعه قبل ما تحمّله على الرسيفر.',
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
        content: const Text('لو كمّلت، التعديلات دي هتضيع.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ارجع')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('كمّل')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _closeFile() async {
    if (_dirty && !await _confirmDiscard()) return;
    setState(() {
      _db = null;
      _plugin = null;
      _dirty = false;
      _grouping = null;
      _groupFilter = null;
      _selected.clear();
    });
  }

  // ------------------------------------------------------------------ tools

  Future<void> _openArabize() async {
    final db = _db;
    if (db == null) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ArabizeScreen(
        db: db,
        formatMaxChars: _plugin!.maxNameChars,
        grouping: _grouping ?? SatelliteGrouping.build(db, nilesat: _nilesat),
      ),
    ));
    if (changed == true) {
      setState(() => _dirty = true);
      _snack('الأسماء اتعرّبت ✨ متنساش تصدّر الملف.');
    }
  }

  Future<void> _openCleaner() async {
    final db = _db;
    if (db == null) return;
    final before = db.allChannels.length;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => CleanerScreen(db: db),
    ));
    if (changed == true) {
      setState(() {
        _dirty = true;
        _selected.clear();
      });
      _snack('اتحذف ${before - db.allChannels.length} قناة 🧹');
    }
  }

  Future<void> _openSatellites() async {
    final db = _db;
    final plugin = _plugin;
    if (db == null || plugin == null) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SatellitesScreen(db: db, plugin: plugin, nilesat: _nilesat),
    ));
    setState(() {
      if (changed == true) _dirty = true;
      _rebuildGrouping();
    });
  }

  Future<void> _applySavedMasterList() async {
    final db = _db;
    if (db == null) return;
    final master = await MasterListRepository.loadAll();
    if (master.isEmpty) {
      _snack('قائمتك الأساسية فاضية. افتح «قائمتي» وجهّزها الأول.');
      return;
    }
    final report = MasterListEngine.applyMasterList(db: db, masterList: master);
    setState(() => _dirty = true);
    _snack('رتّبنا ${report.matchedCount} قناة حسب قائمتك '
        '(${report.missingFromReceiver.length} مش موجودة في الملف).');
  }

  void _openMasterList() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MasterListScreen(currentReceiverDb: _db),
    ));
  }

  void _openOnlineData() {
    Navigator.of(context).push(MaterialPageRoute(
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
      setState(() {
        ch.name = updated;
        _dirty = true;
      });
    }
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

  Future<void> _askMoveTo(Channel ch) async {
    final ctrl = TextEditingController();
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('انقل لرقم'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: 'من 1 لـ ${_list.length}'),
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
    if (n != null && n > 0) _moveChannel(ch, n - 1);
  }

  void _channelActions(Channel ch) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                ch.name,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.edit, color: AppTheme.violet),
              title: const Text('غيّر الاسم'),
              onTap: () {
                Navigator.pop(ctx);
                _renameChannel(ch);
              },
            ),
            ListTile(
              leading: const Icon(Icons.vertical_align_top, color: AppTheme.cyan),
              title: const Text('انقلها لأول القائمة'),
              onTap: () {
                Navigator.pop(ctx);
                _moveChannel(ch, 0);
              },
            ),
            ListTile(
              leading: const Icon(Icons.format_list_numbered, color: AppTheme.cyan),
              title: const Text('انقلها لرقم معيّن'),
              onTap: () {
                Navigator.pop(ctx);
                _askMoveTo(ch);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppTheme.rose),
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
    final ctrl = TextEditingController();
    final choice = await showModalBottomSheet<String>(
      context: context,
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
              leading: const Icon(Icons.vertical_align_top, color: AppTheme.cyan),
              title: const Text('لأول القائمة'),
              onTap: () => Navigator.pop(ctx, 'top'),
            ),
            ListTile(
              leading: const Icon(Icons.vertical_align_bottom, color: AppTheme.cyan),
              title: const Text('لآخر القائمة'),
              onTap: () => Navigator.pop(ctx, 'end'),
            ),
            ListTile(
              leading: const Icon(Icons.format_list_numbered, color: AppTheme.cyan),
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
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('انقلهم لرقم'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: 'من 1 لـ ${_list.length - count + 1}',
            helperText: 'أول قناة مختارة هتبقى بالرقم ده والباقي وراها',
          ),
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
    if (n != null && n > 0) _moveSelected(n - 1);
  }

  void _deleteSelected() {
    final db = _db;
    if (db == null || _selected.isEmpty) return;
    final tvBefore = [...db.tvChannels];
    final radioBefore = [...db.radioChannels];
    late final int removed;
    setState(() {
      removed = db.removeChannels({..._selected});
      _selected.clear();
      _dirty = true;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('اتحذف $removed قناة'),
        action: SnackBarAction(
          label: 'رجّعهم',
          onPressed: () => setState(() {
            db.tvChannels
              ..clear()
              ..addAll(tvBefore);
            db.radioChannels
              ..clear()
              ..addAll(radioBefore);
          }),
        ),
      ));
  }

  void _snack(String msg) {
    if (mounted) showAppSnack(context, msg);
  }

  // -------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _db == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_selecting) {
          setState(() => _selected.clear());
        } else {
          _closeFile();
        }
      },
      child: Scaffold(
        body: SafeArea(child: _db == null ? _buildHome() : _buildEditor(_db!)),
        bottomNavigationBar: _db != null && _selecting ? _buildSelectionBar() : null,
      ),
    );
  }

  Widget _buildHome() {
    final hint = Theme.of(context).hintColor;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        GradientCard(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.satellite_alt, color: Colors.white, size: 30),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'سات ماستر',
                    style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'رتّب قنوات رسيفرك، عرّبها، ونضّفها في دقايق 🚀',
                style: TextStyle(color: Colors.white, fontSize: 17, height: 1.5),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppTheme.violet,
                    minimumSize: const Size(0, 58),
                  ),
                  onPressed: _pickAndLoadFile,
                  icon: const Icon(Icons.folder_open, size: 26),
                  label: const Text('افتح ملف القنوات', style: TextStyle(fontSize: 18)),
                ),
              ),
            ],
          ),
        ),
        const SectionTitle('الملفات المدعومة'),
        const Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(label: Text('GX  .sdx')),
            Chip(label: Text('Sunplus  db15S .bin')),
            Chip(label: Text('Gold Menu  SIPDB .bin')),
            Chip(label: Text('Chmax  .chl')),
          ],
        ),
        const SectionTitle('أدوات'),
        _HomeAction(
          icon: Icons.playlist_add_check,
          color: AppTheme.amber,
          title: 'قائمتي الأساسية',
          subtitle: 'رتّب قنواتك مرة واحدة وطبّقها على أي رسيفر',
          onTap: _openMasterList,
        ),
        const SizedBox(height: 10),
        _HomeAction(
          icon: Icons.cloud_sync,
          color: AppTheme.cyan,
          title: 'التحديث من الإنترنت',
          subtitle: 'أسماء عربية جديدة وترددات النايل سات',
          onTap: _openOnlineData,
        ),
        const SizedBox(height: 20),
        Text(
          'نصيحة: خلّي معاك نسخة من الملف الأصلي قبل ما تحمّل أي ملف متعدّل على الرسيفر.',
          textAlign: TextAlign.center,
          style: TextStyle(color: hint, height: 1.5),
        ),
      ],
    );
  }

  /// Drag-and-drop inside a filtered view: the visible channels swap places
  /// among the positions they already hold; other channels do not move.
  void _reorderVisible(List<Channel> all, List<Channel> visible, int oldIdx, int newIdx) {
    if (newIdx > oldIdx) newIdx -= 1;
    final shown = visible.toSet();
    final slots = [
      for (var i = 0; i < all.length; i++)
        if (shown.contains(all[i])) i,
    ];
    final moved = [...visible];
    moved.insert(newIdx, moved.removeAt(oldIdx));
    setState(() {
      for (var k = 0; k < slots.length; k++) {
        all[slots[k]] = moved[k];
      }
      _dirty = true;
    });
  }

  Widget _buildEditor(ReceiverDatabase db) {
    final all = _list;
    final query = _query.trim().toLowerCase();
    final grouping = _grouping;
    final visible = all.where((c) {
      if (_groupFilter != null && grouping?.groupOf(c)?.key != _groupFilter) return false;
      return query.isEmpty || c.name.toLowerCase().contains(query);
    }).toList();
    final position = {for (var i = 0; i < all.length; i++) all[i]: i};

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          snap: true,
          leading: IconButton(
            tooltip: 'اقفل الملف',
            icon: const Icon(Icons.close),
            onPressed: _closeFile,
          ),
          title: const Text('سات ماستر'),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  backgroundColor: _dirty ? AppTheme.green : null,
                ),
                onPressed: _exportFile,
                icon: const Icon(Icons.ios_share, size: 20),
                label: const Text('تصدير'),
              ),
            ),
          ],
        ),
        SliverToBoxAdapter(child: _buildHeader(db)),
        SliverToBoxAdapter(child: _buildTools()),
        SliverToBoxAdapter(child: _buildFilters(db)),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Text(
                all.isEmpty ? 'مفيش قنوات هنا' : 'مفيش نتايج',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).hintColor, fontSize: 16),
              ),
            ),
          )
        else if (_selecting)
          SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (ctx, i) => _channelTile(db, visible[i], position[visible[i]]!, dragIndex: null),
          )
        else
          SliverReorderableList(
            itemCount: visible.length,
            onReorder: (oldIdx, newIdx) => _reorderVisible(all, visible, oldIdx, newIdx),
            itemBuilder: (ctx, i) => _channelTile(db, visible[i], position[visible[i]]!, dragIndex: i),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 90)),
      ],
    );
  }

  Widget _buildHeader(ReceiverDatabase db) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: GradientCard(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.description, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    db.sourceFileName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                if (_dirty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'متعدّل',
                      style: TextStyle(color: AppTheme.violet, fontWeight: FontWeight.w800, fontSize: 12),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 12),
              child: Text(db.formatLabel, style: const TextStyle(color: Colors.white70)),
            ),
            Row(
              children: [
                StatChip(icon: Icons.tv, value: '${db.tvChannels.length}', label: 'تلفزيون'),
                const SizedBox(width: 8),
                StatChip(icon: Icons.radio, value: '${db.radioChannels.length}', label: 'راديو'),
                const SizedBox(width: 8),
                StatChip(icon: Icons.satellite_alt, value: '${db.satellites.length}', label: 'أقمار'),
                const SizedBox(width: 8),
                StatChip(
                  icon: Icons.settings_input_antenna,
                  value: '${db.transponders.length}',
                  label: 'ترددات',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTools() {
    return SizedBox(
      height: 130,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 0),
        children: [
          ToolTile(icon: Icons.translate, label: 'تعريب\nتلقائي', color: AppTheme.violet, onTap: _openArabize),
          ToolTile(icon: Icons.satellite_alt, label: 'الأقمار\nوترتيبها', color: AppTheme.cyan, onTap: _openSatellites),
          ToolTile(icon: Icons.cleaning_services, label: 'تنظيف\nالقنوات', color: AppTheme.rose, onTap: _openCleaner),
          ToolTile(
              icon: Icons.auto_fix_high,
              label: 'رتّب حسب\nقائمتي',
              color: AppTheme.amber,
              onTap: _applySavedMasterList),
          ToolTile(
              icon: Icons.playlist_add_check, label: 'قائمتي\nالأساسية', color: AppTheme.pink, onTap: _openMasterList),
          ToolTile(icon: Icons.cloud_sync, label: 'ترددات\nالنايل سات', color: AppTheme.cyan, onTap: _openOnlineData),
          ToolTile(icon: Icons.ios_share, label: 'تصدير\nالملف', color: AppTheme.green, onTap: _exportFile),
        ],
      ),
    );
  }

  Widget _buildFilters(ReceiverDatabase db) {
    final grouping = _grouping;
    final counts = <SatelliteGroup, int>{};
    for (final c in _list) {
      final g = grouping?.groupOf(c);
      if (g != null) counts[g] = (counts[g] ?? 0) + 1;
    }
    final satChips = <(SatelliteGroup, int)>[
      for (final g in grouping?.groups ?? const <SatelliteGroup>[])
        if ((counts[g] ?? 0) > 0) (g, counts[g]!),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                icon: const Icon(Icons.tv),
                label: Text('تلفزيون (${db.tvChannels.length})'),
              ),
              ButtonSegment(
                value: true,
                icon: const Icon(Icons.radio),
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
              prefixIcon: const Icon(Icons.search),
              hintText: 'دوّر على قناة...',
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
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
                  : 'اسحب ⠿ علشان ترتّب • دوسة طويلة علشان تختار كذا قناة مع بعض.',
              style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionBar() {
    final all = _list;
    final grouping = _grouping;
    final query = _query.trim().toLowerCase();
    final visible = all.where((c) {
      if (_groupFilter != null && grouping?.groupOf(c)?.key != _groupFilter) return false;
      return query.isEmpty || c.name.toLowerCase().contains(query);
    }).toList();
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
              icon: const Icon(Icons.close),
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
              icon: Icon(allVisibleSelected ? Icons.deselect : Icons.select_all),
              onPressed: () => setState(() {
                allVisibleSelected ? _selected.removeAll(visible) : _selected.addAll(visible);
              }),
            ),
            const SizedBox(width: 4),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
              onPressed: _askMoveSelected,
              icon: const Icon(Icons.open_with, size: 20),
              label: const Text('انقل'),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 42),
                backgroundColor: AppTheme.rose,
              ),
              onPressed: _deleteSelected,
              icon: const Icon(Icons.delete_outline, size: 20),
              label: const Text('احذف'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _channelTile(ReceiverDatabase db, Channel ch, int index, {required int? dragIndex}) {
    final tp = db.findTransponder(ch.tpId);
    final sat = db.satelliteOfChannel(ch);
    final details = [
      if (tp != null) '${tp.frequencyMhz} ${tp.polarityLabel} ${tp.symbolRate}',
      if (sat != null && db.satellites.length > 1) sat.name,
    ].join('  •  ');
    final isArabic = containsArabic(ch.name);
    final selected = _selected.contains(ch);
    final scheme = Theme.of(context).colorScheme;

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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: selected ? null : AppTheme.brandGradient,
                    color: selected ? AppTheme.green : null,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: selected
                      ? const Icon(Icons.check, color: Colors.white)
                      : Text(
                          '${index + 1}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ch.name.isEmpty ? '(من غير اسم)' : ch.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
                if (selected || _selecting)
                  Text(
                    '${index + 1}',
                    style: TextStyle(color: Theme.of(context).hintColor, fontWeight: FontWeight.w700),
                  )
                else if (dragIndex != null)
                  ReorderableDragStartListener(
                    index: dragIndex,
                    child: const Padding(
                      padding: EdgeInsets.all(8),
                      child: Icon(Icons.drag_indicator),
                    ),
                  )
                else
                  const Icon(Icons.more_vert),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeAction extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _HomeAction({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  gradient: AppTheme.toolGradient(color),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(color: Theme.of(context).hintColor)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left),
            ],
          ),
        ),
      ),
    );
  }
}
