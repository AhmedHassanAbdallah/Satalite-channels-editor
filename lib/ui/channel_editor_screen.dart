import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/engine/master_list_engine.dart';
import '../core/models/receiver_database.dart';
import '../core/storage/master_list_repository.dart';
import '../plugins/chmax/chmax_chl_parser.dart';
import '../plugins/gx/gx_sdx_parser.dart';
import '../plugins/sunplus/sunplus_db15s_parser.dart';
import '../plugins/sunplus/sunplus_sipdb_parser.dart';
import 'master_list_screen.dart';

class ChannelEditorScreen extends StatefulWidget {
  const ChannelEditorScreen({super.key});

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

  ReceiverFormatPlugin? _activePlugin;
  ReceiverDatabase? _db;
  String _searchQuery = '';
  String? _statusMessage;

  Future<void> _pickAndLoadFile() async {
    final res = await FilePicker.platform.pickFiles(withData: true);
    if (res == null || res.files.isEmpty) return;

    final file = res.files.first;
    Uint8List? bytes = file.bytes;
    if (bytes == null && file.path != null) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null) return;

    for (final plugin in _plugins) {
      if (plugin.canParse(bytes)) {
        try {
          final parsed = plugin.parse(bytes, fileName: file.name);
          setState(() {
            _activePlugin = plugin;
            _db = parsed;
            _statusMessage =
                'تم التعرف تلقائياً: ${parsed.formatLabel} — ${parsed.tvChannels.length} تلفزيون | ${parsed.radioChannels.length} راديو | ${parsed.transponders.length} تردد';
          });
          return;
        } catch (e) {
          _showSnack('خطأ أثناء قراءة الملف: $e');
          return;
        }
      }
    }

    _showSnack('صيغة الملف غير مدعومة حالياً في الملحقات المثبتة.');
  }

  Future<void> _exportFile() async {
    if (_db == null || _activePlugin == null) return;
    try {
      final exportedBytes = _activePlugin!.export(_db!);
      final dir = await getTemporaryDirectory();
      final outFile = File('${dir.path}/edited_${_db!.sourceFileName}');
      await outFile.writeAsBytes(exportedBytes, flush: true);

      await Share.shareXFiles(
        [XFile(outFile.path)],
        text: 'ملف القنوات المعدل جاهز للرفع على الرسيفر (${_db!.formatLabel})',
      );
    } catch (e) {
      _showSnack('فشل التصدير: $e');
    }
  }

  Future<void> _applySavedMasterList() async {
    if (_db == null) return;
    final master = await MasterListRepository.loadAll();
    if (master.isEmpty) {
      _showSnack('قائمتك الأساسية فارغة — افتح شاشة القائمة الأساسية لإعدادها أولاً.');
      return;
    }
    final report = MasterListEngine.applyMasterList(
      db: _db!,
      masterList: master,
      keepUnmatchedAtEnd: true,
    );
    setState(() {});
    _showSnack(
      'تمت مطابقة ${report.matchedCount} قناة من قائمتك الأساسية (ناقص ${report.missingFromReceiver.length} قناة غير موجودة في ملف الرسيفر).',
    );
  }

  void _openMasterListManager() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MasterListScreen(currentReceiverDb: _db),
      ),
    );
  }

  Future<void> _renameChannel(Channel ch) async {
    final controller = TextEditingController(text: ch.name);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تعديل اسم القناة'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'الاسم الجديد (عربي أو إنجليزي)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (updated != null && updated.isNotEmpty) {
      setState(() => ch.name = updated);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final channels = _db?.tvChannels ?? const <Channel>[];
    final isFiltering = _searchQuery.trim().isNotEmpty;
    final visible = isFiltering
        ? channels
            .where((c) => c.name.toLowerCase().contains(_searchQuery.toLowerCase()))
            .toList()
        : channels;

    return Scaffold(
      appBar: AppBar(
        title: const Text('محرر قنوات الرسيفرات الشامل'),
        actions: [
          IconButton(
            tooltip: 'إدارة القائمة الأساسية والتحديث السحابي',
            icon: const Icon(Icons.playlist_play),
            onPressed: _openMasterListManager,
          ),
          if (_db != null) ...[
            IconButton(
              tooltip: 'تطبيق قائمتي الأساسية على هذا الملف',
              icon: const Icon(Icons.auto_fix_high),
              onPressed: _applySavedMasterList,
            ),
            IconButton(
              tooltip: 'تصدير بنفس الصيغة الأصلية',
              icon: const Icon(Icons.save_alt),
              onPressed: _exportFile,
            ),
          ],
        ],
      ),
      body: _db == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.settings_input_antenna, size: 64),
                    const SizedBox(height: 16),
                    const Text(
                      'ارفع أي ملف قنوات (Sunplus .bin / GX .sdx / SIPDB / Chmax .chl)',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _pickAndLoadFile,
                      icon: const Icon(Icons.folder_open),
                      label: const Text('اختيار ملف القنوات'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _openMasterListManager,
                      icon: const Icon(Icons.playlist_add_check),
                      label: const Text('إدارة قائمتي الأساسية والتحديث السحابي'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                if (_statusMessage != null)
                  Container(
                    width: double.infinity,
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Text(_statusMessage!, style: const TextStyle(fontSize: 13)),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'ابحث باسم القناة...',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
                Expanded(
                  child: isFiltering
                      ? ListView.builder(
                          itemCount: visible.length,
                          itemBuilder: (ctx, idx) => _buildChannelTile(visible[idx], idx),
                        )
                      : ReorderableListView.builder(
                          itemCount: visible.length,
                          onReorder: (oldIdx, newIdx) {
                            setState(() {
                              if (newIdx > oldIdx) newIdx -= 1;
                              final item = _db!.tvChannels.removeAt(oldIdx);
                              _db!.tvChannels.insert(newIdx, item);
                            });
                          },
                          itemBuilder: (ctx, idx) => _buildChannelTile(
                            visible[idx],
                            idx,
                            key: ValueKey(visible[idx].originalIndex),
                          ),
                        ),
                ),
              ],
            ),
      floatingActionButton: _db != null
          ? FloatingActionButton.extended(
              onPressed: _pickAndLoadFile,
              icon: const Icon(Icons.upload_file),
              label: const Text('ملف آخر'),
            )
          : null,
    );
  }

  Widget _buildChannelTile(Channel ch, int index, {Key? key}) {
    final tp = _db?.findTransponder(ch.tpId);
    final tpText = tp != null
        ? '${tp.frequencyMhz} ${tp.polarityLabel} ${tp.symbolRate} | SID ${ch.sid}'
        : 'TP #${ch.tpId} | SID ${ch.sid}';

    return ListTile(
      key: key,
      leading: CircleAvatar(
        radius: 16,
        child: Text('${index + 1}', style: const TextStyle(fontSize: 12)),
      ),
      title: Text(ch.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(tpText, style: const TextStyle(fontSize: 12)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.edit, size: 20),
            onPressed: () => _renameChannel(ch),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, size: 20),
            onPressed: () => setState(() => _db!.tvChannels.remove(ch)),
          ),
          if (_searchQuery.trim().isEmpty) const Icon(Icons.drag_handle),
        ],
      ),
    );
  }
}
