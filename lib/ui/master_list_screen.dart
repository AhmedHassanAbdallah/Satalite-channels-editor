import 'package:flutter/material.dart';
import '../core/models/receiver_database.dart';
import '../core/storage/master_list_repository.dart';
import '../core/sync/cloud_frequency_sync.dart';

/// Dedicated screen to manage Ahmed's personal Master List (القائمة الأساسية)
/// and pull daily frequency updates from the cloud feed.
class MasterListScreen extends StatefulWidget {
  final ReceiverDatabase? currentReceiverDb;
  const MasterListScreen({super.key, this.currentReceiverDb});

  @override
  State<MasterListScreen> createState() => _MasterListScreenState();
}

class _MasterListScreenState extends State<MasterListScreen> {
  List<MasterListEntry> _entries = [];
  bool _loading = true;
  bool _syncing = false;
  String? _lastSync;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await MasterListRepository.loadAll();
    final sync = await MasterListRepository.getLastSyncTime();
    if (!mounted) return;
    setState(() {
      _entries = list;
      _lastSync = sync;
      _loading = false;
    });
  }

  Future<void> _importFromCurrentFile() async {
    final db = widget.currentReceiverDb;
    if (db == null) return;
    final count = await MasterListRepository.importFromReceiverDatabase(db);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('تم حفظ $count قناة من الملف الحالي كقائمة أساسية جديدة.')),
    );
  }

  Future<void> _syncFromCloud() async {
    setState(() => _syncing = true);
    try {
      final result = await CloudFrequencySyncService.fetchLatestFeed();
      if (!mounted) return;
      setState(() => _lastSync = result.updatedAt);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم تحديث ${result.satelliteName}: ${result.transponders.length} تردد متاح.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('اضبط رابط GitHub Pages في cloud_frequency_sync.dart أولاً ($e)'),
        ),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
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
        title: const Text('القائمة الأساسية الخاصة بي'),
        actions: [
          IconButton(
            tooltip: 'تحديث الترددات من الإنترنت',
            icon: _syncing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_sync),
            onPressed: _syncing ? null : _syncFromCloud,
          ),
          if (widget.currentReceiverDb != null)
            IconButton(
              tooltip: 'استيراد الملف المفتوح كقائمة أساسية',
              icon: const Icon(Icons.download_for_offline),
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
                        const Icon(Icons.playlist_add_check, size: 64),
                        const SizedBox(height: 12),
                        const Text(
                          'قائمتك الأساسية فارغة حالياً.\n'
                          'افتح أي ملف رسيفر مرتّب واضغط استيراد، أو أضف قنوات يدوياً.',
                          textAlign: TextAlign.center,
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
                    if (_lastSync != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          'آخر تحديث سحابي: $_lastSync',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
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
                          return ListTile(
                            key: ValueKey('${e.frequencyMhz}_${e.sid}_$i'),
                            leading: CircleAvatar(
                              radius: 15,
                              child: Text('${i + 1}', style: const TextStyle(fontSize: 11)),
                            ),
                            title: Text(e.customName),
                            subtitle: Text(
                              '${e.frequencyMhz} $pol ${e.symbolRate}${e.sid != null ? ' | SID ${e.sid}' : ''}',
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
