import 'package:flutter/material.dart';

import '../core/cleaner/channel_cleaner.dart';
import '../core/data/app_data_service.dart';
import '../core/models/receiver_database.dart';
import 'theme.dart';
import 'widgets.dart';

/// Finds test and adult channels and deletes the ones the user keeps ticked.
/// Pops `true` when channels were removed.
class CleanerScreen extends StatefulWidget {
  final ReceiverDatabase db;

  const CleanerScreen({super.key, required this.db});

  @override
  State<CleanerScreen> createState() => _CleanerScreenState();
}

class _CleanerScreenState extends State<CleanerScreen> {
  List<CleanCandidate>? _candidates;
  String? _error;
  final Set<CleanCandidate> _chosen = {};
  bool _doTest = true;
  bool _doAdult = true;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    try {
      final cleaner = await AppDataService.loadCleaner();
      final found = cleaner.scan(widget.db);
      if (!mounted) return;
      setState(() {
        _candidates = found;
        _chosen
          ..clear()
          ..addAll(found);
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Iterable<CleanCandidate> get _effective => _chosen
      .where((c) => (c.reason == CleanReason.test && _doTest) || (c.reason == CleanReason.adult && _doAdult));

  Future<void> _delete() async {
    final toDelete = _effective.toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_sweep, color: AppTheme.rose, size: 40),
        title: Text('حذف ${toDelete.length} قناة؟'),
        content: const Text('القنوات دي هتتشال من الملف لما تصدّره. الملف الأصلي مش هيتغير.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.rose, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('احذف'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    widget.db.removeChannels({for (final c in toDelete) c.channel});
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final found = _candidates;
    final count = _effective.length;
    return Scaffold(
      appBar: AppBar(title: const Text('تنظيف القنوات')),
      body: _error != null
          ? Center(child: Text('تعذر تحميل قواعد التنظيف: $_error'))
          : found == null
              ? const Center(child: CircularProgressIndicator())
              : _buildBody(found),
      bottomNavigationBar: found == null || found.isEmpty
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppTheme.rose, foregroundColor: Colors.white),
                onPressed: count == 0 ? null : _delete,
                icon: const Icon(Icons.delete_sweep),
                label: Text('احذف $count قناة'),
              ),
            ),
    );
  }

  Widget _buildBody(List<CleanCandidate> found) {
    final tests = found.where((c) => c.reason == CleanReason.test).toList();
    final adults = found.where((c) => c.reason == CleanReason.adult).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        GradientCard(
          gradient: AppTheme.toolGradient(AppTheme.rose),
          child: Row(
            children: [
              const Icon(Icons.cleaning_services, color: Colors.white, size: 36),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  found.isEmpty
                      ? 'الملف نضيف 🎉 مالقيناش قنوات تجريبية ولا إباحية.'
                      : 'لقينا ${tests.length} قناة تجريبية و ${adults.length} قناة إباحية. راجعهم وشيل الصح من أي قناة عايز تسيبها.',
                  style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        if (adults.isNotEmpty)
          _group(
            title: 'قنوات إباحية',
            icon: Icons.no_adult_content,
            color: AppTheme.rose,
            items: adults,
            enabled: _doAdult,
            onToggle: (v) => setState(() => _doAdult = v),
          ),
        if (tests.isNotEmpty)
          _group(
            title: 'قنوات تجريبية / من غير اسم',
            icon: Icons.science_outlined,
            color: AppTheme.amber,
            items: tests,
            enabled: _doTest,
            onToggle: (v) => setState(() => _doTest = v),
          ),
      ],
    );
  }

  Widget _group({
    required String title,
    required IconData icon,
    required Color color,
    required List<CleanCandidate> items,
    required bool enabled,
    required ValueChanged<bool> onToggle,
  }) {
    final hint = Theme.of(context).hintColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          '$title (${items.length})',
          trailing: Switch(value: enabled, onChanged: onToggle),
        ),
        if (enabled)
          Card(
            child: Column(
              children: [
                for (final c in items)
                  CheckboxListTile(
                    value: _chosen.contains(c),
                    onChanged: (v) => setState(() => v == true ? _chosen.add(c) : _chosen.remove(c)),
                    secondary: Icon(icon, color: color),
                    title: Text(
                      c.channel.name.trim().isEmpty ? '(من غير اسم)' : c.channel.name,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${c.channel.isRadio ? 'راديو' : 'تلفزيون'} • SID ${c.channel.sid}',
                      style: TextStyle(color: hint),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
