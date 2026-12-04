import 'package:flutter/material.dart';

import '../core/codecs/arabic_codecs.dart';
import '../core/models/receiver_database.dart';
import '../core/satellites/satellite_groups.dart';
import '../core/sync/cloud_frequency_sync.dart';
import 'theme.dart';
import 'widgets.dart';

/// Why [name] cannot be written as a satellite name, or null when it can.
String? satelliteNameError(ReceiverFormatPlugin plugin, String name) {
  final max = plugin.maxSatelliteNameChars;
  if (max <= 0) return 'الملف ده مش بيسمح بتغيير أسماء الأقمار';
  if (name.trim().isEmpty) return 'اكتب اسم';
  final arabic = containsArabic(name);
  if (arabic && !plugin.satelliteNameAllowsArabic) {
    return 'الملف ده بيقبل أسماء الأقمار بالإنجليزي بس';
  }
  final limit = arabic ? max - 1 : max;
  if (name.trim().length > limit) return 'أقصى طول $limit حرف';
  final unsupported = name.runes.any((r) => r >= 0x80 && !(r >= 0x0600 && r <= 0x06FF));
  if (unsupported) return 'فيه حروف أو رموز الرسيفر مش هيعرف يكتبها';
  if (arabic && Iso88596Codec.encode(name).contains(0x3F) && !name.contains('?')) {
    return 'فيه حروف عربي الرسيفر مش هيعرف يكتبها';
  }
  return null;
}

/// Satellites grouped by dish position: rename satellites and order the
/// channel list by satellite. Pops `true` when something changed.
class SatellitesScreen extends StatefulWidget {
  final ReceiverDatabase db;
  final ReceiverFormatPlugin plugin;
  final List<CloudTransponder> nilesat;

  const SatellitesScreen({
    super.key,
    required this.db,
    required this.plugin,
    this.nilesat = const [],
  });

  @override
  State<SatellitesScreen> createState() => _SatellitesScreenState();
}

class _SatellitesScreenState extends State<SatellitesScreen> {
  late SatelliteGrouping _grouping;
  late List<String> _order;
  bool _changed = false;
  bool _orderChanged = false;

  @override
  void initState() {
    super.initState();
    _grouping = SatelliteGrouping.build(widget.db, nilesat: widget.nilesat);
    _order = [for (final g in _grouping.groups) g.key];
  }

  List<SatelliteGroup> get _groups {
    final byKey = {for (final g in _grouping.groups) g.key: g};
    return [
      for (final k in _order)
        if (byKey[k] != null) byKey[k]!,
      for (final g in _grouping.groups)
        if (!_order.contains(g.key)) g,
    ];
  }

  Map<SatelliteGroup, (int, int)> _counts() {
    final counts = <SatelliteGroup, (int, int)>{};
    for (final ch in widget.db.tvChannels) {
      final g = _grouping.groupOf(ch);
      if (g == null) continue;
      final c = counts[g] ?? (0, 0);
      counts[g] = (c.$1 + 1, c.$2);
    }
    for (final ch in widget.db.radioChannels) {
      final g = _grouping.groupOf(ch);
      if (g == null) continue;
      final c = counts[g] ?? (0, 0);
      counts[g] = (c.$1, c.$2 + 1);
    }
    return counts;
  }

  Future<void> _rename(Satellite s) async {
    final ctrl = TextEditingController(text: s.name);
    String? error;
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('اسم القمر'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            maxLength: widget.plugin.maxSatelliteNameChars,
            textDirection: containsArabic(ctrl.text) ? TextDirection.rtl : TextDirection.ltr,
            decoration: InputDecoration(
              errorText: error,
              helperText: widget.plugin.satelliteNameAllowsArabic
                  ? 'عربي أو إنجليزي'
                  : 'إنجليزي بس (الرسيفر ده مش بيعرض أسماء أقمار عربي)',
            ),
            onChanged: (_) => setLocal(() => error = null),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                final e = satelliteNameError(widget.plugin, ctrl.text);
                if (e != null) {
                  setLocal(() => error = e);
                } else {
                  Navigator.pop(ctx, ctrl.text.trim());
                }
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
    if (updated == null || updated == s.name) return;
    setState(() {
      s.name = updated;
      _changed = true;
      final old = _groups.map((g) => g.key).toList();
      _grouping = SatelliteGrouping.build(widget.db, nilesat: widget.nilesat);
      _order = old;
    });
  }

  /// Stable reorder of TV and radio lists by group order.
  void _sortChannels() {
    final rank = <SatelliteGroup, int>{};
    final groups = _groups;
    for (var i = 0; i < groups.length; i++) {
      rank[groups[i]] = i;
    }
    int rankOf(Channel c) => rank[_grouping.groupOf(c)] ?? groups.length;
    for (final list in [widget.db.tvChannels, widget.db.radioChannels]) {
      final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
      indexed.sort((a, b) {
        final r = rankOf(a.$2).compareTo(rankOf(b.$2));
        return r != 0 ? r : a.$1.compareTo(b.$1);
      });
      list
        ..clear()
        ..addAll(indexed.map((e) => e.$2));
    }
    setState(() {
      _changed = true;
      _orderChanged = false;
    });
    showAppSnack(context, 'القنوات اترتّبت حسب ترتيب الأقمار ✅');
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final counts = _counts();
    final canRename = widget.plugin.maxSatelliteNameChars > 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('الأقمار')),
        body: ReorderableListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          header: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GradientCard(
              child: Row(
                children: [
                  const Icon(Icons.satellite_alt, color: Colors.white, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'الأقمار اللي بتستقبلها بنفس الطبق (زي نايل سات ويوتل سات 8 غرب) متجمّعة كقمر واحد. '
                      'اسحب علشان ترتّب، وبعدين رتّب القنوات على كده.'
                      '${canRename ? ' ودوس ✏️ لتغيير اسم أي قمر.' : ''}',
                      style: const TextStyle(color: Colors.white, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          itemCount: groups.length,
          onReorder: (oldIdx, newIdx) => setState(() {
            if (newIdx > oldIdx) newIdx -= 1;
            final keys = groups.map((g) => g.key).toList();
            final k = keys.removeAt(oldIdx);
            keys.insert(newIdx, k);
            _order = keys;
            _orderChanged = true;
          }),
          itemBuilder: (ctx, i) {
            final g = groups[i];
            final (tv, radio) = counts[g] ?? (0, 0);
            return Padding(
              key: ValueKey(g.key),
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              gradient: AppTheme.brandGradient,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  g.label,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                                ),
                                Text(
                                  '$tv تلفزيون • $radio راديو',
                                  style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12.5),
                                ),
                              ],
                            ),
                          ),
                          ReorderableDragStartListener(
                            index: i,
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.drag_indicator),
                            ),
                          ),
                        ],
                      ),
                      if (g.isUnknown)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'قنوات الملف مش مسجّل لها قمر.',
                            style: TextStyle(color: Theme.of(context).hintColor),
                          ),
                        ),
                      for (final s in g.satellites)
                        Row(
                          children: [
                            const SizedBox(width: 46),
                            const Icon(Icons.subdirectory_arrow_left, size: 18),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                s.name.isEmpty ? 'قمر ${s.id + 1}' : s.name,
                                textDirection: containsArabic(s.name) ? TextDirection.rtl : TextDirection.ltr,
                                textAlign: TextAlign.right,
                              ),
                            ),
                            if (canRename)
                              IconButton(
                                tooltip: 'غيّر اسم القمر',
                                icon: const Icon(Icons.edit, size: 20, color: AppTheme.violet),
                                onPressed: () => _rename(s),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: _orderChanged ? AppTheme.green : null),
            onPressed: groups.length > 1 ? _sortChannels : null,
            icon: const Icon(Icons.sort),
            label: const Text('رتّب القنوات بترتيب الأقمار ده'),
          ),
        ),
      ),
    );
  }
}
