import 'package:flutter/material.dart';

import '../core/data/app_data_service.dart';
import '../core/models/receiver_database.dart';
import '../core/settings/app_settings.dart';
import '../core/sync/cloud_frequency_sync.dart';
import 'theme.dart';
import 'widgets.dart';

String formatDate(DateTime? t) {
  if (t == null) return 'لسه ما اتحدّثش';
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}/${two(l.month)}/${two(l.day)} - ${two(l.hour)}:${two(l.minute)}';
}

/// Internet update of the names dictionary, cleaning rules and Nilesat list,
/// plus the frequencies of the Nilesat feed that the open file is missing.
class OnlineDataScreen extends StatefulWidget {
  final ReceiverDatabase? db;

  const OnlineDataScreen({super.key, this.db});

  @override
  State<OnlineDataScreen> createState() => _OnlineDataScreenState();
}

class _OnlineDataScreenState extends State<OnlineDataScreen> {
  bool _updating = false;
  DateTime? _lastUpdate;
  int? _dictSize;
  NilesatFeed? _feed;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final last = await AppSettings.getLastDataUpdate();
    final dict = await AppDataService.loadDictionary();
    final feed = await AppDataService.loadNilesatFeed();
    if (!mounted) return;
    setState(() {
      _lastUpdate = last;
      _dictSize = dict.size;
      _feed = feed;
    });
  }

  Future<void> _update() async {
    setState(() => _updating = true);
    final r = await AppDataService.updateFromInternet();
    if (!mounted) return;
    setState(() => _updating = false);
    showAppSnack(
      context,
      r.ok
          ? 'تم التحديث ✅ أحدث أسماء وترددات بقت عندك.'
          : r.notPublished.isNotEmpty
              ? 'السيرفر شغال، بس البيانات لسه مش منشورة على الفرع الرئيسي للمشروع. التطبيق هيستخدم النسخة اللي جواه.'
              : r.updatedFiles > 0
                  ? 'اتحدّث ${r.updatedFiles} ملف، وفيه ${r.failedFiles.length} ما اتحمّلش. جرّب تاني.'
                  : 'مفيش إنترنت أو السيرفر مش متاح دلوقتي. جرّب تاني.',
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    final db = widget.db;
    final missing = (feed != null && db != null)
        ? CloudFrequencySyncService.findMissingTransponders(db, feed.transponders)
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('التحديث من الإنترنت')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          GradientCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.cloud_sync, color: Colors.white, size: 34),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'بيانات بتتحدّث كل يوم',
                        style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  'قاموس الأسماء العربية، قوائم القنوات التجريبية والإباحية، وترددات النايل سات 7 غرب.',
                  style: TextStyle(color: Colors.white, height: 1.5),
                ),
                const SizedBox(height: 6),
                Text(
                  'آخر تحديث: ${formatDate(_lastUpdate)}',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppTheme.violet,
                    ),
                    onPressed: _updating ? null : _update,
                    icon: _updating
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.download),
                    label: Text(_updating ? 'جاري التحديث...' : 'حدّث دلوقتي'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _InfoBox(
                icon: Icons.translate,
                color: AppTheme.violet,
                value: _dictSize?.toString() ?? '…',
                label: 'قناة في القاموس',
              ),
              const SizedBox(width: 10),
              _InfoBox(
                icon: Icons.settings_input_antenna,
                color: AppTheme.cyan,
                value: feed?.transponders.length.toString() ?? '…',
                label: 'تردد نايل سات',
              ),
            ],
          ),
          if (feed != null && feed.updatedAt.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'ترددات النايل سات محدّثة بتاريخ: ${formatDate(DateTime.tryParse(feed.updatedAt))}',
                style: TextStyle(color: Theme.of(context).hintColor),
              ),
            ),
          if (missing != null) ...[
            SectionTitle('ترددات نايل سات ناقصة في ملفك (${missing.length})'),
            if (missing.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.verified, color: AppTheme.green),
                  title: Text('ملفك فيه كل ترددات النايل سات 👌'),
                ),
              )
            else ...[
              Text(
                'دي ترددات موجودة على النايل سات ومش موجودة في الملف. ضيفها من قائمة البحث في الرسيفر لو عايز قنواتها.',
                style: TextStyle(color: Theme.of(context).hintColor, height: 1.5),
              ),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    for (final t in missing)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.add_circle_outline, color: AppTheme.cyan),
                        title: Text(
                          '${t.frequencyMhz} ${t.polarityLabel} ${t.symbolRate}',
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                        ),
                        trailing: Text('FEC ${t.fec}', textDirection: TextDirection.ltr),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String value;
  final String label;

  const _InfoBox({
    required this.icon,
    required this.color,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                    Text(label, style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
