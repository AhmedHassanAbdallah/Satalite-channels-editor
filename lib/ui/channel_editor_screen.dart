import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/arabize/arabizer.dart';
import '../core/codecs/arabic_codecs.dart';
import '../core/engine/master_list_engine.dart';
import '../core/models/receiver_database.dart';
import '../core/settings/app_settings.dart';
import '../core/storage/master_list_repository.dart';
import '../plugins/chmax/chmax_chl_parser.dart';
import '../plugins/gx/gx_sdx_parser.dart';
import '../plugins/sunplus/sunplus_db15s_parser.dart';
import '../plugins/sunplus/sunplus_sipdb_parser.dart';
import 'arabize_screen.dart';
import 'cleaner_screen.dart';
import 'master_list_screen.dart';
import 'online_data_screen.dart';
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

  /// null = all satellites.
  int? _satFilter;
  String _query = '';
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final f = widget.initialFile;
    if (f != null) {
      _plugin = f.$1;
      _db = f.$2;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<Channel> get _list => _showRadio ? (_db?.radioChannels ?? const []) : (_db?.tvChannels ?? const []);

  bool get _isFiltered => _query.trim().isNotEmpty || _satFilter != null;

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
          _satFilter = null;
          _query = '';
          _searchCtrl.clear();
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
    try {
      final bytes = plugin.export(db);
      final dir = Directory('${(await getTemporaryDirectory()).path}/export');
      await dir.create(recursive: true);
      // Same file name as the original: receivers often only accept that name.
      final outFile = File('${dir.path}/${db.sourceFileName}');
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
    });
  }

  // ------------------------------------------------------------------ tools

  Future<void> _openArabize() async {
    final db = _db;
    if (db == null) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => ArabizeScreen(db: db, formatMaxChars: _plugin!.maxNameChars),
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
      setState(() => _dirty = true);
      _snack('اتحذف ${before - db.allChannels.length} قناة 🧹');
    }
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

  void _snack(String msg) {
    if (mounted) showAppSnack(context, msg);
  }

  // -------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _db == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeFile();
      },
      child: Scaffold(
        body: SafeArea(child: _db == null ? _buildHome() : _buildEditor(_db!)),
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

  Widget _buildEditor(ReceiverDatabase db) {
    final all = _list;
    final query = _query.trim().toLowerCase();
    final visible = all.where((c) {
      if (_satFilter != null) {
        final id = db.satelliteOfChannel(c)?.id ?? unknownSatelliteId;
        if (id != _satFilter) return false;
      }
      return query.isEmpty || c.name.toLowerCase().contains(query);
    }).toList();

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
        else if (_isFiltered)
          SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (ctx, i) => _channelTile(db, visible[i], all.indexOf(visible[i]), reorder: false),
          )
        else
          SliverReorderableList(
            itemCount: visible.length,
            onReorder: (oldIdx, newIdx) {
              setState(() {
                if (newIdx > oldIdx) newIdx -= 1;
                final item = all.removeAt(oldIdx);
                all.insert(newIdx, item);
                _dirty = true;
              });
            },
            itemBuilder: (ctx, i) => _channelTile(db, visible[i], i, reorder: true),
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
          ToolTile(
              icon: Icons.translate, label: 'تعريب\nتلقائي', color: AppTheme.violet, onTap: _openArabize),
          ToolTile(
              icon: Icons.cleaning_services,
              label: 'تنظيف\nالقنوات',
              color: AppTheme.rose,
              onTap: _openCleaner),
          ToolTile(
              icon: Icons.auto_fix_high,
              label: 'رتّب حسب\nقائمتي',
              color: AppTheme.amber,
              onTap: _applySavedMasterList),
          ToolTile(
              icon: Icons.playlist_add_check,
              label: 'قائمتي\nالأساسية',
              color: AppTheme.pink,
              onTap: _openMasterList),
          ToolTile(
              icon: Icons.cloud_sync,
              label: 'ترددات\nالنايل سات',
              color: AppTheme.cyan,
              onTap: _openOnlineData),
          ToolTile(icon: Icons.ios_share, label: 'تصدير\nالملف', color: AppTheme.green, onTap: _exportFile),
        ],
      ),
    );
  }

  Widget _buildFilters(ReceiverDatabase db) {
    final counts = <int, int>{};
    for (final c in _list) {
      final id = db.satelliteOfChannel(c)?.id ?? unknownSatelliteId;
      counts[id] = (counts[id] ?? 0) + 1;
    }
    final satChips = <(int, String, int)>[
      for (final s in db.satellites)
        if ((counts[s.id] ?? 0) > 0) (s.id, s.name.isEmpty ? 'قمر ${s.id + 1}' : s.name, counts[s.id]!),
      if ((counts[unknownSatelliteId] ?? 0) > 0 && counts.length > 1)
        (unknownSatelliteId, 'غير محدد', counts[unknownSatelliteId]!),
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
              _satFilter = null;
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
                      selected: _satFilter == null,
                      onSelected: (_) => setState(() => _satFilter = null),
                    ),
                  ),
                  for (final s in satChips)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text('${s.$2} (${s.$3})'),
                        selected: _satFilter == s.$1,
                        onSelected: (_) => setState(() => _satFilter = s.$1),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (_isFiltered)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'الترتيب بالسحب متاح لما تلغي البحث وتختار «كل الأقمار».',
                style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _channelTile(ReceiverDatabase db, Channel ch, int index, {required bool reorder}) {
    final tp = db.findTransponder(ch.tpId);
    final sat = db.satelliteOfChannel(ch);
    final details = [
      if (tp != null) '${tp.frequencyMhz} ${tp.polarityLabel} ${tp.symbolRate}',
      if (sat != null && db.satellites.length > 1) sat.name,
    ].join('  •  ');
    final isArabic = containsArabic(ch.name);

    return Padding(
      key: ObjectKey(ch),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _channelActions(ch),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: AppTheme.brandGradient,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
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
                if (reorder)
                  ReorderableDragStartListener(
                    index: index,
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
