import 'package:flutter/material.dart';

import '../core/library/ready_files.dart';
import '../core/library/receiver_catalog.dart';
import 'file_opener.dart';
import 'library_screen.dart';
import 'receivers_view.dart';
import 'theme.dart';
import 'widgets.dart';

/// Ready channel files published with the app: the receiver catalog
/// (receiver_files/, by receiver model) and our own groups (ready_files/).
/// Download, keep in "My files" and open.
class ReadyFilesScreen extends StatefulWidget {
  const ReadyFilesScreen({super.key});

  @override
  State<ReadyFilesScreen> createState() => _ReadyFilesScreenState();
}

class _ReadyFilesScreenState extends State<ReadyFilesScreen> {
  final _catalog = ReadyFilesCatalog();
  final _receiverCatalog = ReceiverCatalog();
  List<ReadyFile>? _files;
  ReceiverCatalogData _receivers = ReceiverCatalogData.empty;
  bool _byReceiver = true;
  Set<String> _new = {};
  bool _loading = false;
  String? _error;
  String? _downloading;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final (files, receivers) = await (
        _catalog.fetch().then<List<ReadyFile>?>((f) => f, onError: (_) => null),
        _receiverCatalog.fetch().then<ReceiverCatalogData?>((r) => r, onError: (_) => null),
      ).wait;
      if (files == null && receivers == null) throw StateError('offline');
      final all = [...?files, ...?receivers?.asReadyFiles()];
      if (receivers != null) await ReceiverCatalogNotice.markSeen(receivers);
      final fresh = await ReadyFilesCatalog.newKeys(all);
      await ReadyFilesCatalog.markSeen(all);
      if (mounted) {
        setState(() {
          _files = files ?? _files ?? const [];
          _receivers = receivers ?? _receivers;
          if (_receivers.receivers.isEmpty) _byReceiver = false;
          _new = fresh;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'مش قادرين نوصل للإنترنت. اتأكد من الاتصال وجرّب تاني.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(ReadyFile f) async {
    setState(() => _downloading = f.key);
    try {
      final bytes = await _catalog.download(f);
      if (!mounted) return;
      setState(() => _downloading = null);
      await openChannelBytes(context, f.fileName, bytes, saveKind: 'ready');
    } catch (e) {
      if (mounted) showAppSnack(context, 'التحميل ما نجحش: $e');
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  /// The view switch and the "new files" banner.
  List<Widget> _header() => [
        if (_receivers.receivers.isNotEmpty && (_files ?? const []).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, icon: Icon(Icons.router_rounded), label: Text('حسب الريسيفر')),
                ButtonSegment(value: false, icon: Icon(Icons.folder_copy_rounded), label: Text('مجموعات الملفات')),
              ],
              selected: {_byReceiver},
              onSelectionChanged: (v) => setState(() => _byReceiver = v.first),
            ),
          ),
        if (_new.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GradientCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const Icon(Icons.new_releases_rounded, color: Colors.white),
                  const SizedBox(width: 10),
                  Text(
                    '${_new.length} ملف جديد أو متحدّث',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final files = _files;
    final groups = <String, List<ReadyFile>>{};
    for (final f in files ?? const <ReadyFile>[]) {
      groups.putIfAbsent(f.group.isEmpty ? 'ملفات' : f.group, () => []).add(f);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('ملفات جاهزة'),
        actions: [
          IconButton(tooltip: 'تحديث', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: _loading && files == null
          ? const Center(child: CircularProgressIndicator())
          : _error != null && files == null
              ? Center(
                  child: EmptyState(
                    icon: Icons.wifi_off_rounded,
                    title: 'مفيش اتصال',
                    text: _error!,
                    action: FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('جرّب تاني'),
                    ),
                  ),
                )
              : (files ?? const []).isEmpty && _receivers.receivers.isEmpty
                  ? const Center(
                      child: EmptyState(
                        icon: Icons.inventory_2_rounded,
                        title: 'لسه مفيش ملفات جاهزة',
                        text: 'أول ما نرفع ملفات قنوات مترتّبة ومعرّبة هتلاقيها هنا، '
                            'وهيظهرلك «جديد» على أي ملف يتحدّث.',
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: _byReceiver
                          ? ReceiversBrowser(
                              data: _receivers,
                              catalog: _receiverCatalog,
                              newKeys: _new,
                              header: _header(),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                              children: [
                                ..._header(),
                                for (final MapEntry(key: group, value: list) in groups.entries) ...[
                                  SectionTitle(group),
                                  if (list.any((f) => f.isImage))
                                    _Photos(photos: [
                                      for (final f in list)
                                        if (f.isImage) f
                                    ]),
                                  for (final f in list.where((f) => !f.isImage))
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: _ReadyTile(
                                        file: f,
                                        isNew: _new.contains(f.key),
                                        busy: _downloading == f.key,
                                        onTap: _downloading == null ? () => _open(f) : null,
                                      ),
                                    ),
                                ],
                              ],
                            ),
                    ),
    );
  }
}

class _ReadyTile extends StatelessWidget {
  final ReadyFile file;
  final bool isNew;
  final bool busy;
  final VoidCallback? onTap;

  const _ReadyTile({required this.file, required this.isNew, required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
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
                  gradient: AppTheme.toolGradient(AppTheme.cyan),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(Icons.download_rounded, color: Colors.white),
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
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                          ),
                        ),
                        if (isNew)
                          Container(
                            margin: const EdgeInsetsDirectional.only(start: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                            decoration: BoxDecoration(color: AppTheme.purple, borderRadius: BorderRadius.circular(8)),
                            child: const Text(
                              'جديد',
                              style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                          ),
                      ],
                    ),
                    Text(
                      [file.fileName, if (file.updated.isNotEmpty) file.updated].join('  •  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: hint, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              else
                const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.chevron_left_rounded)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Photos of the receivers a group is for; a tap shows one full size.
class _Photos extends StatelessWidget {
  final List<ReadyFile> photos;

  const _Photos({required this.photos});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        height: 92,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: photos.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, i) {
            final f = photos[i];
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => showDialog<void>(
                context: context,
                builder: (ctx) => Dialog(
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: InteractiveViewer(
                    child: Image.network(f.url.toString(), fit: BoxFit.contain, errorBuilder: _broken),
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Image.network(
                  f.url.toString(),
                  width: 120,
                  height: 92,
                  fit: BoxFit.cover,
                  semanticLabel: f.title,
                  errorBuilder: _broken,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  static Widget _broken(BuildContext context, Object error, StackTrace? stack) => Container(
        width: 120,
        height: 92,
        alignment: Alignment.center,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: const Icon(Icons.image_not_supported_outlined),
      );
}
