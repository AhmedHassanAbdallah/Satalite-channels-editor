import 'package:flutter/material.dart';

import '../core/library/receiver_catalog.dart';
import 'file_opener.dart';
import 'library_screen.dart' show EmptyState;
import 'theme.dart';
import 'widgets.dart';

/// Receiver models of the catalog with a search field; a tap opens the
/// receiver's files.
class ReceiversBrowser extends StatefulWidget {
  final ReceiverCatalogData data;
  final ReceiverCatalog catalog;

  /// [ReadyFile.key]s of files new on this phone.
  final Set<String> newKeys;

  /// Widgets shown above the list (banners).
  final List<Widget> header;

  /// Processor family selected at first (e.g. "HiSilicon").
  final String? family;

  const ReceiversBrowser({
    super.key,
    required this.data,
    required this.catalog,
    required this.newKeys,
    this.header = const [],
    this.family,
  });

  @override
  State<ReceiversBrowser> createState() => _ReceiversBrowserState();
}

class _ReceiversBrowserState extends State<ReceiversBrowser> {
  String _query = '';
  late String? _family = widget.family;

  bool _hasNew(ReceiverModel r) =>
      widget.newKeys.isNotEmpty && widget.data.filesOf(r).any((f) => widget.newKeys.contains(f.asReadyFile('').key));

  @override
  Widget build(BuildContext context) {
    final list = widget.data.search(_query, family: _family);
    final families = widget.data.families;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: widget.header.length + 2 + (list.isEmpty ? 1 : list.length),
      itemBuilder: (context, i) {
        if (i < widget.header.length) return widget.header[i];
        i -= widget.header.length;
        if (i == 1) {
          // Processor family, as Dish's "HiSilicon files" section.
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('كل المعالجات'),
                  selected: _family == null,
                  onSelected: (_) => setState(() => _family = null),
                ),
                for (final f in families)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 6),
                    child: ChoiceChip(
                      label: Text(f),
                      selected: _family == f,
                      onSelected: (_) => setState(() => _family = _family == f ? null : f),
                    ),
                  ),
              ],
            ),
          );
        }
        if (i > 1) i--;
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: TextField(
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'دوّر باسم الريسيفر أو المعالج (${widget.data.receivers.length} ريسيفر)',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          );
        }
        if (list.isEmpty) {
          return const Padding(
            padding: EdgeInsets.only(top: 24),
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: 'مالقيناش ريسيفر بالاسم ده',
              text: 'جرّب جزء من الاسم أو اسم المعالج (مثلاً 1506 أو GX).',
            ),
          );
        }
        final r = list[i - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _ReceiverTile(
            receiver: r,
            files: widget.data.filesOf(r),
            isNew: _hasNew(r),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => ReceiverScreen(
                receiver: r,
                files: widget.data.newestFirst(r),
                catalog: widget.catalog,
                newKeys: widget.newKeys,
              ),
            )),
          ),
        );
      },
    );
  }
}

class _ReceiverTile extends StatelessWidget {
  final ReceiverModel receiver;
  final List<ReceiverFile> files;
  final bool isNew;
  final VoidCallback onTap;

  const _ReceiverTile({required this.receiver, required this.files, required this.isNew, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final editable = files.where((f) => f.editable == true).length;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ReceiverPhoto(receiver: receiver, size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            receiver.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                        ),
                        if (isNew) const _Badge('جديد', AppTheme.purple),
                      ],
                    ),
                    if (receiver.mainChips.isNotEmpty)
                      Text(
                        receiver.mainChips.join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: hint, fontSize: 12),
                      ),
                    Text(
                      editable == files.length
                          ? '${files.length} ملف'
                          : '${files.length} ملف • $editable منهم بيتعدّل في التطبيق',
                      style: TextStyle(color: hint, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

/// The receiver's photo, or an icon when it has none.
class ReceiverPhoto extends StatelessWidget {
  final ReceiverModel receiver;
  final double size;

  const ReceiverPhoto({super.key, required this.receiver, required this.size});

  @override
  Widget build(BuildContext context) {
    final url = receiver.imageUrl;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: AppTheme.toolGradient(AppTheme.brand),
        borderRadius: BorderRadius.circular(size / 3.5),
      ),
      child: Icon(Icons.router_rounded, color: Colors.white, size: size / 2),
    );
    if (url == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 3.5),
      child: Container(
        width: size,
        height: size,
        color: Colors.white,
        child: Image.network(
          url.toString(),
          fit: BoxFit.contain,
          semanticLabel: receiver.name,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}

/// One receiver: its chips and files, filtered by satellites, language and
/// religion.
class ReceiverScreen extends StatefulWidget {
  final ReceiverModel receiver;
  final List<ReceiverFile> files;
  final ReceiverCatalog catalog;
  final Set<String> newKeys;

  const ReceiverScreen({
    super.key,
    required this.receiver,
    required this.files,
    required this.catalog,
    this.newKeys = const {},
  });

  @override
  State<ReceiverScreen> createState() => _ReceiverScreenState();
}

class _ReceiverScreenState extends State<ReceiverScreen> {
  String? _sats, _language, _religion;
  int? _downloading;

  List<ReceiverFile> get _shown => [
        for (final f in widget.files)
          if ((_sats == null || f.sats == _sats) &&
              (_language == null || f.language == _language) &&
              (_religion == null || f.religion == _religion))
            f
      ];

  /// Files with a tag (flash read, chosen by chip, not tried on this model)
  /// are confirmed first, as in Dish.
  Future<bool> _confirm(ReceiverFileRef? ref) async {
    final tag = ref?.tag;
    if (tag == null) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ref!.note ?? 'قبل التنزيل'),
        content: Text('خُد نسخة احتياطية من ملف الريسيفر الأصلي الأول. الملف ده التطبيق ماجرّبهوش على الموديل ده.'
            '${tag == 'flash' ? '\n\nده صورة فلاش كاملة، مش قنوات بس (بتتكتب بالبروجرامر).' : ''}'
            '${tag == 'chip' ? '\n\nاتأكد إن نوع المعالج مطابق لريسيفرك.' : ''}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نزّل')),
        ],
      ),
    );
    return ok == true;
  }

  /// Downloads (size and SHA-256 checked), then opens it in the editor or,
  /// with [saveOnly], hands it over as it is (save to the phone, USB, share).
  Future<void> _open(ReceiverFile f, ReceiverFileRef? ref, {bool saveOnly = false}) async {
    if (!await _confirm(ref) || !mounted) return;
    setState(() => _downloading = f.id);
    try {
      final bytes = await widget.catalog.download(f);
      if (!mounted) return;
      setState(() => _downloading = null);
      if (saveOnly) {
        await shareFileBytes(context, f.name, bytes);
      } else {
        await openChannelBytes(context, f.name, bytes, saveKind: 'ready');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, 'التحميل ما نجحش: ${e is FormatException ? e.message : e}');
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  /// Choice chips for one attribute; hidden when every file has the same value.
  Widget? _filter(
    String label,
    Map<String, String> labels,
    String Function(ReceiverFile) of,
    String? value,
    ValueChanged<String?> set,
  ) {
    final values = {for (final f in widget.files) of(f)}.where(labels.containsKey).toList();
    if (values.length < 2) return null;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(width: 8),
          ChoiceChip(label: const Text('الكل'), selected: value == null, onSelected: (_) => setState(() => set(null))),
          for (final v in values)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 6),
              child: ChoiceChip(
                label: Text(labels[v]!),
                selected: value == v,
                onSelected: (_) => setState(() => set(value == v ? null : v)),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.receiver;
    final refs = {for (final ref in r.files) ref.id: ref};
    final shown = _shown;
    final filters = [
      _filter('الأقمار', ReceiverFile.satsLabels, (f) => f.sats, _sats, (v) => _sats = v),
      _filter('اللغة', ReceiverFile.languageLabels, (f) => f.language, _language, (v) => _language = v),
      _filter('الترتيب', ReceiverFile.religionLabels, (f) => f.religion, _religion, (v) => _religion = v),
    ].whereType<Widget>();
    return Scaffold(
      appBar: AppBar(title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Row(
            children: [
              ReceiverPhoto(receiver: r, size: 96),
              const SizedBox(width: 14),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in r.chips)
                      Chip(label: Text(c, style: const TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...filters,
          SectionTitle('الملفات (${shown.length}) • الأحدث الأول'),
          for (final f in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _FileTile(
                file: f,
                note: refs[f.id]?.note,
                isNew: widget.newKeys.contains(f.asReadyFile('').key),
                busy: _downloading == f.id,
                onTap: _downloading == null ? () => _open(f, refs[f.id]) : null,
                onSave: _downloading == null ? () => _open(f, refs[f.id], saveOnly: true) : null,
              ),
            ),
          if (widget.files.any((f) => f.editable == false))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'الملفات المكتوب عليها «تحميل بس» نوعها لسه التطبيق مش بيعدّله: تقدر تحفظها أو تبعتها '
                'وتنزّلها على الريسيفر زي ما هي.',
                style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12.5),
              ),
            ),
        ],
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  final ReceiverFile file;
  final String? note;
  final bool isNew;
  final bool busy;
  final VoidCallback? onTap;

  /// Save or share the file as it is, without opening it.
  final VoidCallback? onSave;

  const _FileTile({
    required this.file,
    required this.note,
    required this.isNew,
    required this.busy,
    this.onTap,
    this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final editable = file.editable == true;
    final details = [
      if (file.author.isNotEmpty) 'ترتيب ${file.author}',
      if (editable && file.tv + file.radio > 0) '${file.tv} تلفزيون • ${file.radio} راديو',
      _size(file.size),
      if (file.date.isNotEmpty) file.date,
    ].join('  •  ');
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  gradient: AppTheme.toolGradient(editable ? AppTheme.cyan : AppTheme.amber),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(editable ? Icons.edit_note_rounded : Icons.download_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            file.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                        ),
                        if (isNew) const _Badge('جديد', AppTheme.purple),
                        if (!editable) const _Badge('تحميل بس', AppTheme.amber),
                      ],
                    ),
                    Text(
                      [file.name, if (file.format.isNotEmpty) file.format].join('  •  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: hint, fontSize: 12),
                    ),
                    if (details.isNotEmpty)
                      Text(details,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: hint, fontSize: 12)),
                    if (note != null) Text(note!, style: const TextStyle(color: AppTheme.amber, fontSize: 12)),
                  ],
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              else
                IconButton(
                  tooltip: 'حفظ الملف زي ما هو',
                  onPressed: onSave,
                  icon: const Icon(Icons.save_alt_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _size(int bytes) =>
      bytes >= 1 << 20 ? '${(bytes / (1 << 20)).toStringAsFixed(1)} MB' : '${(bytes / 1024).round()} KB';
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  const _Badge(this.text, this.color);

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsetsDirectional.only(start: 6),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
      );
}
