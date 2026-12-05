import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models/receiver_database.dart';
import '../core/satellites/satellite_groups.dart';
import '../core/sync/kingofsat.dart';
import '../core/sync/missing_channels.dart';
import 'theme.dart';
import 'widgets.dart';

/// What the user picked: the editor adds it (so the change can be undone).
class KingOfSatPick {
  final List<MissingChannel> channels;

  /// Satellites of the file at the position (new transponders go there).
  final List<Satellite> satellites;

  /// Give new channels their Arabic name when it is known.
  final bool arabic;

  const KingOfSatPick(this.channels, this.satellites, this.arabic);
}

/// Channels KingOfSat lists for a satellite position of the file that the
/// file does not have, with their frequencies; returns the ones to add.
class KingOfSatScreen extends StatefulWidget {
  final ReceiverDatabase db;
  final ReceiverFormatPlugin plugin;
  final SatelliteGrouping grouping;
  final KingOfSat? source;

  const KingOfSatScreen({super.key, required this.db, required this.plugin, required this.grouping, this.source});

  @override
  State<KingOfSatScreen> createState() => _KingOfSatScreenState();
}

class _Position {
  final double kos;
  final List<SatelliteGroup> groups;

  _Position(this.kos, this.groups);

  List<Satellite> get satellites => [for (final g in groups) ...g.satellites];
}

class _KingOfSatScreenState extends State<KingOfSatScreen> {
  late final List<_Position> _positions = _findPositions();
  _Position? _pos;

  bool _loading = false;
  String? _error;
  List<MissingChannel>? _missing;
  final Set<MissingChannel> _picked = {};

  bool _freeOnly = true;
  bool _tv = true;
  bool _radio = true;
  bool _arabic = true;
  final _search = TextEditingController();

  bool get _canCreate => widget.plugin is ChannelCreatingFormat;
  bool get _canAddTps => widget.plugin is TransponderAddingFormat;

  /// Satellites whose position the file does not tell: KingOfSat's list
  /// recognises them by their transponders.
  late final List<Satellite> _unplaced = [
    for (final g in widget.grouping.groups)
      if (!g.isUnknown && g.position == null) ...g.satellites,
  ];

  /// Satellites compared with the last fetch.
  List<Satellite> _satellites = const [];

  List<_Position> _findPositions() {
    final by = <double, List<SatelliteGroup>>{};
    for (final g in widget.grouping.groups) {
      if (g.isUnknown || g.satellites.isEmpty) continue;
      final k = KingOfSat.nearest(g.position);
      if (k != null) (by[k] ??= []).add(g);
    }
    if (by.isEmpty && _unplaced.isNotEmpty) {
      return [for (final (p, _) in KingOfSat.positions) _Position(p, const [])];
    }
    int channels(List<SatelliteGroup> gs) {
      final ids = {for (final g in gs) ...g.satelliteIds};
      return widget.db.allChannels.where((c) => ids.contains(widget.db.satelliteOfChannel(c)?.id)).length;
    }

    return [for (final e in by.entries) _Position(e.key, e.value)]
      ..sort((a, b) => channels(b.groups) - channels(a.groups));
  }

  @override
  void initState() {
    super.initState();
    if (_positions.isNotEmpty) _pos = _positions.first;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _fetch({bool refresh = false}) async {
    final p = _pos;
    if (p == null) return;
    setState(() {
      _loading = true;
      _error = null;
      _missing = null;
    });
    try {
      final kos = await (widget.source ?? KingOfSat()).fetch(p.kos, refresh: refresh);
      final sats = [...p.satellites, ...MissingChannels.recognise(widget.db, _unplaced, kos)];
      if (sats.isEmpty) {
        throw FormatException('ملفك مافيهوش ${KingOfSat.label(p.kos)}.');
      }
      final missing = MissingChannels.find(widget.db, {for (final s in sats) s.id}, kos);
      setState(() {
        _satellites = sats;
        _missing = missing;
        _picked
          ..clear()
          ..addAll(missing.where(_defaultPick));
      });
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'مش قادرين نوصل لموقع KingOfSat دلوقتي. اتأكد من النت وجرّب تاني.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _defaultPick(MissingChannel m) => !m.channel.encrypted;

  List<MissingChannel> get _shown {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final m in _missing ?? const <MissingChannel>[])
        if ((!_freeOnly || !m.channel.encrypted) &&
            (m.channel.radio ? _radio : _tv) &&
            (q.isEmpty || m.channel.name.toLowerCase().contains(q)))
          m,
    ];
  }

  void _done() {
    final p = _pos;
    final shown = _shown.toSet();
    final items =
        (_missing ?? const <MissingChannel>[]).where((m) => _picked.contains(m) && shown.contains(m)).toList();
    if (p == null || items.isEmpty) return;
    Navigator.pop(context, KingOfSatPick(items, _satellites, _arabic));
  }

  void _copy() {
    final lines = <String>[];
    KosTransponder? last;
    for (final m in _shown) {
      if (m.transponder != last) {
        last = m.transponder;
        lines.add('${last.frequencyMhz} ${last.polarityLabel} ${last.symbolRate}');
      }
      lines.add('  ${m.channel.name} (SID ${m.channel.sid})');
    }
    Clipboard.setData(ClipboardData(text: lines.join('\n')));
    showAppSnack(context, 'اتنسخت القائمة');
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    final missing = _missing;
    final shown = _shown;
    final picked = shown.where(_picked.contains).length;
    final newTps = {
      for (final m in shown)
        if (_picked.contains(m) && m.fileTransponder == null)
          '${m.transponder.frequencyMhz}${m.transponder.polarityLabel}'
    }.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('قنوات ناقصة من KingOfSat'),
        actions: [
          if (missing != null && shown.isNotEmpty)
            IconButton(tooltip: 'انسخ القائمة', icon: const Icon(Icons.copy_rounded), onPressed: _copy),
        ],
      ),
      body: _positions.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'مش عارفين أقمار الملف ده على أنهي مكان في السما، فمش هنقدر نقارنه بـ KingOfSat.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: hint, height: 1.6),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
              children: [
                Text(
                  'بنجيب من موقع KingOfSat كل قنوات القمر بتردداتها، ونوريك اللي مش موجود في ملفك عشان تضيفه.',
                  style: TextStyle(color: hint, height: 1.5),
                ),
                const SectionTitle('القمر'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in _positions)
                      ChoiceChip(
                        label: Text(KingOfSat.label(p.kos)),
                        tooltip: p.groups.map((g) => g.membersLabel).join('، '),
                        selected: _pos == p,
                        onSelected: (_) => setState(() {
                          _pos = p;
                          _missing = null;
                          _error = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _loading ? null : _fetch,
                  icon: _loading
                      ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                      : const Icon(Icons.travel_explore_rounded),
                  label: Text(_loading ? 'بنقرا الموقع…' : 'هات القنوات الناقصة'),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(_error!, style: const TextStyle(color: AppTheme.rose, height: 1.5)),
                  ),
                if (missing != null) ..._results(missing, shown, hint),
              ],
            ),
      bottomNavigationBar: missing == null || shown.isEmpty || (!_canCreate && !_canAddTps)
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppTheme.green),
                onPressed: picked == 0 || (!_canCreate && newTps == 0) ? null : _done,
                icon: const Icon(Icons.add_rounded),
                label: Text(_canCreate
                    ? 'ضيف $picked قناة${newTps > 0 ? ' و$newTps تردد' : ''}'
                    : 'ضيف $newTps تردد بس (القنوات تيجي بالبحث)'),
              ),
            ),
    );
  }

  List<Widget> _results(List<MissingChannel> missing, List<MissingChannel> shown, Color hint) {
    final groups = <KosTransponder, List<MissingChannel>>{};
    for (final m in shown) {
      (groups[m.transponder] ??= []).add(m);
    }
    return [
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          FilterChip(
            label: const Text('المفتوحة بس'),
            selected: _freeOnly,
            onSelected: (v) => setState(() => _freeOnly = v),
          ),
          FilterChip(label: const Text('تلفزيون'), selected: _tv, onSelected: (v) => setState(() => _tv = v)),
          FilterChip(label: const Text('راديو'), selected: _radio, onSelected: (v) => setState(() => _radio = v)),
        ],
      ),
      if (_canCreate)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _arabic,
          onChanged: (v) => setState(() => _arabic = v),
          title: const Text('سمّيها بالعربي'),
          subtitle: const Text('لو الاسم في القاموس أو عدّلته قبل كده'),
        ),
      if (!_canCreate && shown.isNotEmpty)
        Card(
          color: AppTheme.amber.withValues(alpha: 0.15),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              _canAddTps
                  ? 'النوع ده من الملفات مش بيسمح نضيف قنوات بأمان، بس نقدر نضيف تردداتها، '
                      'وبعدين اعمل بحث على الترددات الجديدة في الرسيفر.'
                  : 'النوع ده من الملفات مش بيسمح نضيف قنوات ولا ترددات. انسخ القائمة وضيفها بالبحث اليدوي في الرسيفر.',
              style: const TextStyle(height: 1.5),
            ),
          ),
        ),
      TextField(
        controller: _search,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'دوّر باسم القناة'),
      ),
      SectionTitle(
        missing.isEmpty
            ? 'ملفك فيه كل قنوات القمر ده 🎉'
            : shown.isEmpty
                ? 'مفيش قنوات بالاختيارات دي'
                : '${shown.length} قناة مش في ملفك',
        trailing: shown.isEmpty
            ? null
            : TextButton(
                onPressed: () => setState(() {
                  final all = shown.every(_picked.contains);
                  all ? _picked.removeAll(shown) : _picked.addAll(shown);
                }),
                child: Text(shown.every(_picked.contains) ? 'شيل الكل' : 'اختار الكل'),
              ),
      ),
      for (final e in groups.entries) ...[
        _TpHeader(
          tp: e.key,
          isNew: e.value.first.fileTransponder == null,
          value: e.value.every(_picked.contains)
              ? true
              : e.value.any(_picked.contains)
                  ? null
                  : false,
          onChanged: (v) => setState(() => v == true ? _picked.addAll(e.value) : _picked.removeAll(e.value)),
        ),
        for (final m in e.value)
          CheckboxListTile(
            dense: true,
            value: _picked.contains(m),
            onChanged: (v) => setState(() => v == true ? _picked.add(m) : _picked.remove(m)),
            secondary: Icon(
              m.channel.radio ? Icons.radio_rounded : Icons.tv_rounded,
              color: m.channel.encrypted ? AppTheme.amber : AppTheme.cyan,
            ),
            title: Text(
              m.channel.name,
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              [
                'SID ${m.channel.sid}',
                if (m.channel.hd) 'HD',
                if (m.channel.category.isNotEmpty) m.channel.category,
                if (m.channel.encrypted) '🔒 ${m.channel.encryption}',
                if (m.sameName != null) 'عندك قناة بنفس الاسم على تردد تاني',
              ].join(' • '),
            ),
          ),
      ],
    ];
  }
}

class _TpHeader extends StatelessWidget {
  final KosTransponder tp;
  final bool isNew;
  final bool? value;
  final ValueChanged<bool?> onChanged;

  const _TpHeader({required this.tp, required this.isNew, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Checkbox(tristate: true, value: value, onChanged: (_) => onChanged(value != true)),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: '${tp.frequencyMhz} ${tp.polarityLabel} ${tp.symbolRate}',
                  style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.5),
                ),
                TextSpan(text: '  ${tp.satellite}', style: TextStyle(color: Theme.of(context).hintColor)),
              ]),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
            ),
          ),
          if (isNew)
            Container(
              margin: const EdgeInsetsDirectional.only(start: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.green.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text('تردد جديد', style: TextStyle(color: AppTheme.green, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
