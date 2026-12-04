import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models/receiver_database.dart';
import '../core/satellites/satellite_groups.dart';
import '../core/sync/cloud_frequency_sync.dart';
import '../core/sync/transponder_tables.dart';
import 'theme.dart';
import 'widgets.dart';

enum _Source { nilesat, internet, typed }

/// Finds transponders a satellite is missing and adds them where the file
/// format allows it. Returns true when the file changed.
class TranspondersScreen extends StatefulWidget {
  final ReceiverDatabase db;
  final ReceiverFormatPlugin plugin;
  final SatelliteGrouping grouping;
  final List<CloudTransponder> nilesat;

  const TranspondersScreen({
    super.key,
    required this.db,
    required this.plugin,
    required this.grouping,
    required this.nilesat,
  });

  @override
  State<TranspondersScreen> createState() => _TranspondersScreenState();
}

class _TranspondersScreenState extends State<TranspondersScreen> {
  late final List<SatelliteGroup> _groups =
      widget.grouping.groups.where((g) => !g.isUnknown && g.satellites.isNotEmpty).toList();
  SatelliteGroup? _group;
  _Source _source = _Source.internet;
  final _textCtrl = TextEditingController();

  bool _loading = false;
  String? _error;
  List<CloudTransponder>? _missing;
  final Set<CloudTransponder> _picked = {};
  bool _changed = false;

  bool get _canAdd => widget.plugin is TransponderAddingFormat;

  @override
  void initState() {
    super.initState();
    if (_groups.isNotEmpty) _selectGroup(_groups.first);
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  bool _isNilesat(SatelliteGroup g) => g.position != null && (g.position! + 7).abs() < 1.5;

  void _selectGroup(SatelliteGroup g) {
    setState(() {
      _group = g;
      _missing = null;
      _error = null;
      _picked.clear();
      _source = _isNilesat(g) && widget.nilesat.isNotEmpty ? _Source.nilesat : _Source.internet;
    });
  }

  Future<void> _search() async {
    final g = _group;
    if (g == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _missing = null;
    });
    try {
      final List<CloudTransponder> table;
      switch (_source) {
        case _Source.nilesat:
          table = widget.nilesat;
        case _Source.typed:
          table = TransponderTables.parseFreeText(_textCtrl.text);
          if (table.isEmpty) throw const FormatException('اكتب كل تردد في سطر: 11747 H 27500');
        case _Source.internet:
          final pos = g.position;
          if (pos == null) throw const FormatException('مكان القمر ده مش معروف، اكتب الترددات بنفسك.');
          table = await TransponderTables().forPosition(pos);
          if (table.isEmpty) throw const FormatException('مالقيناش جدول ترددات للمكان ده.');
      }
      final missing = TransponderTables.missing(widget.db, g.satelliteIds, table);
      setState(() {
        _missing = missing;
        _picked
          ..clear()
          ..addAll(missing);
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'مش قادرين نوصل للإنترنت دلوقتي. جرّب تاني أو اكتب الترددات بنفسك.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _add() {
    final g = _group;
    final Object adder = widget.plugin;
    if (g == null || adder is! TransponderAddingFormat || _picked.isEmpty) return;
    final satId = g.satellites.first.id;
    var n = 0;
    try {
      for (final t in _missing!.where(_picked.contains)) {
        adder.addTransponder(widget.db, satId, t.frequencyMhz, t.symbolRate, t.polarity);
        n++;
      }
    } catch (e) {
      showAppSnack(context, 'اتضاف $n بس: $e');
    }
    setState(() {
      _changed = _changed || n > 0;
      _missing = _missing!.where((t) => !_picked.contains(t)).toList();
      _picked.clear();
    });
    if (n > 0) showAppSnack(context, 'اتضاف $n تردد على ${g.label} ✓ متنساش تصدّر الملف.');
  }

  void _copy() {
    final text = [
      for (final t in _missing ?? const <CloudTransponder>[]) '${t.frequencyMhz} ${t.polarityLabel} ${t.symbolRate}'
    ].join('\n');
    Clipboard.setData(ClipboardData(text: text));
    showAppSnack(context, 'اتنسخت القائمة');
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final missing = _missing;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('ترددات ناقصة')),
        body: _groups.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text('الملف مافيهوش أقمار معروفة.', style: TextStyle(color: hint)),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                children: [
                  const SectionTitle('القمر'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final g in _groups)
                        ChoiceChip(
                          label: Text(g.label),
                          tooltip: g.membersLabel,
                          selected: _group == g,
                          onSelected: (_) => _selectGroup(g),
                        ),
                    ],
                  ),
                  const SectionTitle('هنجيب الترددات منين؟'),
                  SegmentedButton<_Source>(
                    segments: [
                      if (_group != null && _isNilesat(_group!) && widget.nilesat.isNotEmpty)
                        const ButtonSegment(
                            value: _Source.nilesat, icon: Icon(Icons.today_rounded), label: Text('يومي')),
                      const ButtonSegment(
                          value: _Source.internet, icon: Icon(Icons.public_rounded), label: Text('الإنترنت')),
                      const ButtonSegment(value: _Source.typed, icon: Icon(Icons.edit_rounded), label: Text('أكتبها')),
                    ],
                    selected: {_source},
                    onSelectionChanged: (s) => setState(() {
                      _source = s.first;
                      _missing = null;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    switch (_source) {
                      _Source.nilesat => 'قائمة النايل سات اللي بتتحدث كل يوم.',
                      _Source.internet => 'جداول الترددات المفتوحة على الإنترنت لمكان القمر ده.',
                      _Source.typed => 'الصق أو اكتب الترددات، كل تردد في سطر: 11747 H 27500',
                    },
                    style: TextStyle(color: hint),
                  ),
                  if (_source == _Source.typed) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _textCtrl,
                      minLines: 4,
                      maxLines: 8,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(hintText: '11747 H 27500\n12034 V 27500'),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _loading ? null : _search,
                    icon: _loading
                        ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                        : const Icon(Icons.search_rounded),
                    label: const Text('دوّر على الناقص'),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(_error!, style: const TextStyle(color: AppTheme.rose, height: 1.5)),
                    ),
                  if (missing != null) ...[
                    SectionTitle(
                      missing.isEmpty ? 'مفيش ترددات ناقصة 🎉' : '${missing.length} تردد مش موجود في الملف',
                      trailing: missing.isEmpty
                          ? null
                          : IconButton(tooltip: 'انسخ', icon: const Icon(Icons.copy_rounded), onPressed: _copy),
                    ),
                    if (!_canAdd && missing.isNotEmpty)
                      Card(
                        color: AppTheme.amber.withValues(alpha: 0.15),
                        child: const Padding(
                          padding: EdgeInsets.all(14),
                          child: Text(
                            'النوع ده من الملفات مش بيسمح نضيف ترددات من التطبيق بأمان. '
                            'ضيفها من قائمة البحث اليدوي في الرسيفر.',
                            style: TextStyle(height: 1.5),
                          ),
                        ),
                      ),
                    for (final t in missing)
                      CheckboxListTile(
                        value: _picked.contains(t),
                        onChanged:
                            _canAdd ? (v) => setState(() => v == true ? _picked.add(t) : _picked.remove(t)) : null,
                        title: Text(
                          '${t.frequencyMhz}  ${t.polarityLabel}  ${t.symbolRate}',
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.5),
                        ),
                        subtitle: Text(t.polarityLabel == 'H' ? 'أفقي' : 'رأسي'),
                      ),
                  ],
                ],
              ),
        bottomNavigationBar: _canAdd && (missing?.isNotEmpty ?? false)
            ? SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AppTheme.green),
                  onPressed: _picked.isEmpty ? null : _add,
                  icon: const Icon(Icons.add_rounded),
                  label: Text('ضيف ${_picked.length} تردد'),
                ),
              )
            : null,
      ),
    );
  }
}
