import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/library/file_library.dart';
import 'file_opener.dart';
import 'theme.dart';
import 'widgets.dart';

/// Opens a saved file in the editor (the copy is not saved again).
Future<void> openLibraryEntry(BuildContext context, LibraryEntry e) async {
  try {
    final bytes = await FileLibrary.instance.read(e);
    if (!context.mounted) return;
    await openChannelBytes(context, e.name, bytes, saveKind: null);
  } catch (err) {
    if (context.mounted) showAppSnack(context, 'الملف ده مش موجود تاني: $err');
  }
}

String _size(int b) => b < 1024
    ? '$b بايت'
    : b < 1024 * 1024
        ? '${(b / 1024).toStringAsFixed(0)} ك.ب'
        : '${(b / 1024 / 1024).toStringAsFixed(1)} م.ب';

String _date(DateTime d) {
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  final time = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  if (days == 0) return 'النهارده $time';
  if (days == 1) return 'امبارح $time';
  return '${d.day}/${d.month}/${d.year}';
}

(IconData, Color, String) _kind(String kind) => switch (kind) {
      'edited' => (Icons.edit_note_rounded, AppTheme.green, 'متعدّل'),
      'ready' => (Icons.cloud_done_rounded, AppTheme.cyan, 'جاهز'),
      _ => (Icons.description_rounded, AppTheme.violet, 'أصلي'),
    };

/// One saved file.
class LibraryTile extends StatelessWidget {
  final LibraryEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  const LibraryTile({super.key, required this.entry, required this.onTap, this.onMore});

  @override
  Widget build(BuildContext context) {
    final (icon, color, label) = _kind(entry.kind);
    final hint = Theme.of(context).hintColor;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onMore,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 4, 10),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration:
                    BoxDecoration(gradient: AppTheme.toolGradient(color), borderRadius: BorderRadius.circular(15)),
                child: Icon(icon, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        label,
                        if (entry.tv + entry.radio > 0) '${entry.tv} تلفزيون • ${entry.radio} راديو',
                        _date(entry.savedAt),
                      ].join('  •  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: hint, fontSize: 12.5),
                    ),
                    if (entry.formatLabel.isNotEmpty)
                      Text(
                        '${entry.formatLabel} • ${_size(entry.size)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: hint, fontSize: 11.5),
                      ),
                  ],
                ),
              ),
              if (onMore != null)
                IconButton(onPressed: onMore, icon: const Icon(Icons.more_vert_rounded))
              else
                const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.chevron_left_rounded)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "My files": every file opened, exported or downloaded, kept on the phone.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<LibraryEntry>? _all;
  String _filter = 'all';
  String _query = '';

  @override
  void initState() {
    super.initState();
    libraryRevision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    libraryRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await FileLibrary.instance.list();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _rename(LibraryEntry e) async {
    final ctrl = TextEditingController(text: e.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اسم الملف'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (name == null || name.isEmpty || name == e.name) return;
    await FileLibrary.instance.rename(e, name);
    notifyLibraryChanged();
  }

  Future<void> _share(LibraryEntry e) async {
    try {
      final bytes = await FileLibrary.instance.read(e);
      final dir = Directory('${(await getTemporaryDirectory()).path}/export');
      await dir.create(recursive: true);
      final f = File('${dir.path}/${e.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}');
      await f.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path)]));
    } catch (err) {
      if (mounted) showAppSnack(context, 'مش قادرين نشارك الملف: $err');
    }
  }

  Future<void> _delete(LibraryEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.rose, size: 40),
        title: const Text('تمسح الملف؟'),
        content: Text('«${e.name}» هيتمسح من ملفاتي بس، مش من مكانه الأصلي.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لأ')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.rose),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('امسح'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await FileLibrary.instance.delete(e);
    notifyLibraryChanged();
  }

  void _more(LibraryEntry e) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(e.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            for (final (icon, color, label, action) in [
              (Icons.edit_note_rounded, AppTheme.violet, 'افتحه وعدّل', () => openLibraryEntry(context, e)),
              (Icons.drive_file_rename_outline_rounded, AppTheme.cyan, 'غيّر الاسم', () => _rename(e)),
              (Icons.ios_share_rounded, AppTheme.green, 'شاركه أو احفظه', () => _share(e)),
              (Icons.delete_outline_rounded, AppTheme.rose, 'امسحه', () => _delete(e)),
            ])
              ListTile(
                leading: Icon(icon, color: color),
                title: Text(label),
                onTap: () {
                  Navigator.pop(ctx);
                  action();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    final hint = Theme.of(context).hintColor;
    final q = _query.trim().toLowerCase();
    final shown = (all ?? const <LibraryEntry>[])
        .where((e) => (_filter == 'all' || e.kind == _filter) && (q.isEmpty || e.name.toLowerCase().contains(q)))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('ملفاتي')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => pickAndOpen(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('افتح ملف'),
      ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : all.isEmpty
              ? const _Empty(
                  icon: Icons.folder_open_rounded,
                  title: 'لسه مفيش ملفات',
                  text: 'أي ملف تفتحه أو تصدّره بيتحفظ هنا تلقائي، علشان ترجعله في أي وقت حتى لو الأصلي اتمسح.',
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    children: [
                      if (all.length > 5)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TextField(
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search_rounded),
                              hintText: 'دوّر في ملفاتك...',
                            ),
                            onChanged: (v) => setState(() => _query = v),
                          ),
                        ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final (id, label) in [
                              ('all', 'الكل'),
                              ('opened', 'الأصلية'),
                              ('edited', 'المتعدّلة'),
                              ('ready', 'الجاهزة'),
                            ])
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 8),
                                child: ChoiceChip(
                                  label: Text(label),
                                  selected: _filter == id,
                                  onSelected: (_) => setState(() => _filter = id),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (shown.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(30),
                          child: Text('مفيش ملفات هنا', textAlign: TextAlign.center, style: TextStyle(color: hint)),
                        ),
                      for (final e in shown)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child:
                              LibraryTile(entry: e, onTap: () => openLibraryEntry(context, e), onMore: () => _more(e)),
                        ),
                    ],
                  ),
                ),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;

  const _Empty({required this.icon, required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: AppTheme.violet.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 48, color: AppTheme.violet),
            ),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: Theme.of(context).hintColor, height: 1.6),
            ),
          ],
        ),
      ),
    );
  }
}

/// Empty / error state used by other tabs.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  const EmptyState({super.key, required this.icon, required this.title, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Empty(icon: icon, title: title, text: text),
        if (action != null) action!,
      ],
    );
  }
}
