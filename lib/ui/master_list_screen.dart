import 'package:flutter/material.dart';
import '../core/models/receiver_database.dart';
import '../core/storage/master_list_repository.dart';
import 'online_data_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Dedicated screen to manage Ahmed's personal Master List (القائمة الأساسية)
/// and pull daily frequency updates from the cloud feed.
class MasterListScreen extends StatefulWidget {
  final ReceiverDatabase? currentReceiverDb;

  /// The open file's plugin, so the list keeps each channel's PIDs.
  final Object? plugin;

  /// Opened from the editor: pops `true` when the user asks to put the list
  /// into the open file.
  const MasterListScreen({super.key, this.currentReceiverDb, this.plugin});

  @override
  State<MasterListScreen> createState() => _MasterListScreenState();
}

class _MasterListScreenState extends State<MasterListScreen> {
  List<MasterListEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await MasterListRepository.loadAll();
    if (!mounted) return;
    setState(() {
      _entries = list;
      _loading = false;
    });
  }

  Future<void> _importFromCurrentFile() async {
    final db = widget.currentReceiverDb;
    if (db == null) return;
    if (_entries.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('تعتمد الملف المفتوح كقائمتك؟'),
          content: const Text(
            'قائمتك الحالية هتتمسح وتتبدل بقنوات الملف المفتوح.\n\n'
            'لو عايز تحط قائمتك في الملف، استخدم «استوردها في الملف المفتوح» اللي تحت.',
            style: TextStyle(height: 1.6),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('اعتمده')),
          ],
        ),
      );
      if (ok != true) return;
    }
    final count = await MasterListRepository.importFromReceiverDatabase(db, plugin: widget.plugin);
    await _load();
    if (!mounted) return;
    showAppSnack(context, 'اتحفظت $count قناة من الملف المفتوح كقائمتك الأساسية ✅');
  }

  void _openOnlineData() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => OnlineDataScreen(db: widget.currentReceiverDb),
    ));
  }

  Future<void> _addManualEntry() async {
    final nameCtrl = TextEditingController();
    final freqCtrl = TextEditingController();
    final srCtrl = TextEditingController(text: '27500');
    final sidCtrl = TextEditingController();
    Polarity pol = Polarity.horizontal;

    final saved = await showDialog<MasterListEntry>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('إضافة قناة للقائمة الأساسية'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم القناة المفضل'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: freqCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'التردد (مثال: 11785)'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('القطبية: '),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('أفقي H'),
                      selected: pol == Polarity.horizontal,
                      onSelected: (_) => setDlg(() => pol = Polarity.horizontal),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('عمودي V'),
                      selected: pol == Polarity.vertical,
                      onSelected: (_) => setDlg(() => pol = Polarity.vertical),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: srCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'معدل الترميز (SR)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: sidCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'SID (اختياري للدقة القصوى)'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final freq = int.tryParse(freqCtrl.text.trim());
                final sr = int.tryParse(srCtrl.text.trim()) ?? 27500;
                if (nameCtrl.text.trim().isEmpty || freq == null) return;
                Navigator.pop(
                  ctx,
                  MasterListEntry(
                    targetOrder: _entries.length + 1,
                    customName: nameCtrl.text.trim(),
                    frequencyMhz: freq,
                    polarity: pol,
                    symbolRate: sr,
                    sid: int.tryParse(sidCtrl.text.trim()),
                  ),
                );
              },
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );

    if (saved != null) {
      _entries.add(saved);
      await MasterListRepository.saveAll(_entries);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('قائمتي الأساسية'),
        actions: [
          IconButton(
            tooltip: 'التحديث من الإنترنت',
            icon: const Icon(Icons.cloud_sync),
            onPressed: _openOnlineData,
          ),
          if (widget.currentReceiverDb != null)
            IconButton(
              tooltip: 'اعتمد الملف المفتوح كقائمتك',
              icon: const Icon(Icons.save_as_rounded),
              onPressed: _importFromCurrentFile,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.playlist_add_check, size: 72, color: AppTheme.amber),
                        const SizedBox(height: 12),
                        const Text(
                          'قائمتك الأساسية فاضية.\n'
                          'افتح ملف رسيفر مترتّب على مزاجك واعتمده كقائمتك، أو ضيف قنوات بإيدك.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 16, height: 1.6),
                        ),
                        const SizedBox(height: 16),
                        if (widget.currentReceiverDb != null)
                          FilledButton.icon(
                            onPressed: _importFromCurrentFile,
                            icon: const Icon(Icons.download),
                            label: const Text('اعتماد الملف المفتوح كقائمة أساسية'),
                          ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: ReorderableListView.builder(
                        itemCount: _entries.length,
                        onReorder: (oldIdx, newIdx) async {
                          if (newIdx > oldIdx) newIdx -= 1;
                          final item = _entries.removeAt(oldIdx);
                          _entries.insert(newIdx, item);
                          setState(() {});
                          await MasterListRepository.saveAll(_entries);
                        },
                        itemBuilder: (ctx, i) {
                          final e = _entries[i];
                          final pol = e.polarity == Polarity.vertical ? 'V' : 'H';
                          final sat = e.satelliteName?.trim() ?? '';
                          return ListTile(
                            key: ValueKey('${e.frequencyMhz}_${e.sid}_$i'),
                            leading: CircleAvatar(
                              radius: 15,
                              child: Text('${i + 1}', style: const TextStyle(fontSize: 11)),
                            ),
                            title: Text(e.isRadio ? '📻 ${e.customName}' : e.customName),
                            subtitle: Text(
                              '${e.frequencyMhz} $pol ${e.symbolRate}${e.sid != null ? ' • SID ${e.sid}' : ''}'
                              '${sat.isNotEmpty ? ' • $sat' : ''}',
                              textDirection: TextDirection.ltr,
                              textAlign: TextAlign.right,
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20),
                              onPressed: () async {
                                _entries.removeAt(i);
                                setState(() {});
                                await MasterListRepository.saveAll(_entries);
                              },
                            ),
                          );
                        },
                      ),
                    ),
                    if (widget.currentReceiverDb != null)
                      SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 88, 12),
                          child: SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () => Navigator.pop(context, true),
                              icon: const Icon(Icons.move_to_inbox_rounded),
                              label: const Text('استوردها في الملف المفتوح'),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addManualEntry,
        tooltip: 'إضافة قناة',
        child: const Icon(Icons.add),
      ),
    );
  }
}
