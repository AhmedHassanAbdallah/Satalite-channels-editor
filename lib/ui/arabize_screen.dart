import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/arabize/arabizer.dart';
import '../core/arabize/online_name_lookup.dart';
import '../core/data/app_data_service.dart';
import '../core/models/receiver_database.dart';
import '../core/satellites/satellite_groups.dart';
import '../core/settings/app_settings.dart';
import '../core/tools/learned_names.dart';
import 'theme.dart';
import 'widgets.dart';

/// Auto-Arabization: pick satellites and name length, preview, then apply.
/// Pops `true` when names were changed.
class ArabizeScreen extends StatefulWidget {
  final ReceiverDatabase db;
  final int formatMaxChars;

  /// Satellites on one dish position count as one (Nilesat + Eutelsat 8W).
  final SatelliteGrouping grouping;

  const ArabizeScreen({
    super.key,
    required this.db,
    required this.formatMaxChars,
    required this.grouping,
  });

  @override
  State<ArabizeScreen> createState() => _ArabizeScreenState();
}

class _ArabizeScreenState extends State<ArabizeScreen> {
  ChannelNameDictionary? _dict;
  String? _loadError;
  int _maxLen = AppSettings.defaultNameLength;
  bool _allSatellites = true;
  final Set<String> _selectedGroups = {};
  bool _includeRadio = true;
  bool _transliterate = true;
  bool _online = true;

  /// (done, total) while names are looked up online.
  (int, int)? _searching;

  ArabizeReport? _report;
  final Set<ArabizeProposal> _chosen = {};
  bool _showNotFound = false;

  int get _maxAllowed => math.min(AppSettings.maxNameLength, widget.formatMaxChars);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await LearnedNames.instance.ensureLoaded();
    try {
      final dict = await AppDataService.loadDictionary();
      final len = await AppSettings.getMaxNameLength();
      if (!mounted) return;
      setState(() {
        _dict = dict;
        _maxLen = len.clamp(AppSettings.minNameLength, _maxAllowed);
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = '$e');
    }
  }

  /// (group, channel count) of groups that have channels.
  List<(SatelliteGroup, int)> _satelliteGroups() {
    final counts = <SatelliteGroup, int>{};
    for (final ch in widget.db.allChannels) {
      final g = widget.grouping.groupOf(ch);
      if (g != null) counts[g] = (counts[g] ?? 0) + 1;
    }
    return [
      for (final g in widget.grouping.groups)
        if ((counts[g] ?? 0) > 0) (g, counts[g]!),
    ];
  }

  Future<void> _preview() async {
    final dict = _dict;
    if (dict == null) return;
    if (!_allSatellites && _selectedGroups.isEmpty) {
      showAppSnack(context, 'اختار قمر واحد على الأقل');
      return;
    }
    AppSettings.setMaxNameLength(_maxLen);
    final arabizer = Arabizer(dict);
    ArabizeReport run(Map<String, String> online) => arabizer.propose(
          db: widget.db,
          maxLength: _maxLen,
          satelliteIds: _allSatellites
              ? null
              : {
                  for (final g in widget.grouping.groups)
                    if (_selectedGroups.contains(g.key)) ...g.satelliteIds,
                },
          includeRadio: _includeRadio,
          transliterateUnknown: _transliterate,
          onlineNames: online,
          learnedNames: LearnedNames.instance.map,
        );
    var report = run(const {});
    if (_online) {
      // Names the dictionary does not know: look for their official Arabic name.
      final unknown = arabizer.namesToLookUp([
        ...report.proposals
            .where((p) => p.source != ArabizeSource.dictionary && p.source != ArabizeSource.learned)
            .map((p) => p.channel),
        ...report.notFound,
      ]).toList();
      if (unknown.isNotEmpty) {
        setState(() => _searching = (0, unknown.length));
        final found = await OnlineNameLookup().lookup(
          unknown,
          onProgress: (done, total) {
            if (mounted) setState(() => _searching = (done, total));
          },
        );
        if (!mounted) return;
        setState(() => _searching = null);
        if (found.isNotEmpty) report = run(found);
      }
    }
    if (!mounted) return;
    setState(() {
      _report = report;
      _chosen
        ..clear()
        ..addAll(report.proposals);
      _showNotFound = false;
    });
  }

  /// The user writes their own name: it replaces the proposal (and the
  /// other channels with the same old name) and goes to the personal
  /// dictionary, so every file after this one gets it first.
  Future<void> _editProposal(ArabizeReport report, ArabizeProposal p) async {
    final controller = TextEditingController(text: p.newName);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اكتب الاسم اللي يعجبك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.oldName, textDirection: TextDirection.ltr, style: TextStyle(color: Theme.of(ctx).hintColor)),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: _maxLen,
              decoration: const InputDecoration(hintText: 'الاسم بالعربي'),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
            Text(
              'هيتحفظ في قاموسك الشخصي، وأي ملف بعد كده فيه «${p.oldName}» هياخد الاسم ده الأول.',
              style: TextStyle(color: Theme.of(ctx).hintColor, fontSize: 12.5, height: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (!mounted || updated == null || updated.isEmpty || updated == p.newName) return;
    final key = Arabizer.learnedKey(p.oldName);
    final learned = LearnedNames.instance.learn(p.oldName, updated, dictionary: _dict);
    setState(() {
      for (final q in report.proposals) {
        if (q == p || Arabizer.learnedKey(q.oldName) == key) {
          q.newName = updated;
          if (learned) q.source = ArabizeSource.learned;
          _chosen.add(q);
        }
      }
    });
    showAppSnack(
      context,
      learned
          ? 'اتحفظ «$updated» في قاموسك الشخصي 👌'
          : 'اتغيّر الاسم في الملف ده بس (القاموس الشخصي بيحفظ الأسماء العربية).',
    );
  }

  void _apply() {
    for (final p in _chosen) {
      p.channel.name = p.newName;
    }
    Navigator.pop(context, _chosen.isNotEmpty);
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return PopScope(
      canPop: report == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _report = null);
      },
      child: Scaffold(
        appBar: AppBar(title: Text(report == null ? 'التعريب التلقائي' : 'راجع الأسماء الجديدة')),
        body: _loadError != null
            ? Center(child: Text('تعذر تحميل قاموس الأسماء: $_loadError'))
            : _dict == null
                ? const Center(child: CircularProgressIndicator())
                : report == null
                    ? _buildOptions()
                    : _buildPreview(report),
        bottomNavigationBar: _dict == null
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: report == null
                    ? _searching != null
                        ? _SearchProgress(done: _searching!.$1, total: _searching!.$2)
                        : FilledButton.icon(
                            onPressed: _preview,
                            icon: const Icon(Icons.auto_awesome),
                            label: const Text('اعرض الأسماء المقترحة'),
                          )
                    : FilledButton.icon(
                        onPressed: _chosen.isEmpty ? null : _apply,
                        icon: const Icon(Icons.check_circle),
                        label: Text('طبّق على ${_chosen.length} قناة'),
                      ),
              ),
      ),
    );
  }

  Widget _buildOptions() {
    final groups = _satelliteGroups();
    final dict = _dict!;
    final sample = Arabizer(dict).arabicNameFor('Al Jazeera HD', _maxLen) ?? '';
    final sample2 = Arabizer(dict).arabicNameFor('MBC Masr', _maxLen) ?? '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        GradientCard(
          child: Row(
            children: [
              const Icon(Icons.translate, color: Colors.white, size: 36),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'هنحوّل أسماء القنوات الإنجليزي لاسمها العربي المعروف من قاموس فيه ${dict.size} قناة، وبيتحدّث من الإنترنت.',
                  style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.5),
                ),
              ),
            ],
          ),
        ),
        const SectionTitle('تعريب إيه؟'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('كل الأقمار'),
              avatar: const Icon(Icons.public, size: 18),
              selected: _allSatellites,
              onSelected: (_) => setState(() => _allSatellites = true),
            ),
            ChoiceChip(
              label: const Text('أقمار معيّنة'),
              avatar: const Icon(Icons.satellite_alt, size: 18),
              selected: !_allSatellites,
              onSelected: (_) => setState(() => _allSatellites = false),
            ),
          ],
        ),
        if (!_allSatellites) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (g, n) in groups)
                    FilterChip(
                      label: Text('${g.label}  ($n)'),
                      tooltip: g.membersLabel,
                      selected: _selectedGroups.contains(g.key),
                      onSelected: (v) => setState(() {
                        v ? _selectedGroups.add(g.key) : _selectedGroups.remove(g.key);
                      }),
                    ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: const Text('يشمل قنوات الراديو', style: TextStyle(fontWeight: FontWeight.w700)),
          value: _includeRadio,
          onChanged: (v) => setState(() => _includeRadio = v),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: const Text('دوّر على الاسم الرسمي على الإنترنت', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('للقنوات اللي مش في القاموس: بندوّر على اسمها العربي الرسمي (ويكي بيانات)'),
          value: _online,
          onChanged: (v) => setState(() => _online = v),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: const Text('عرّب كل القنوات', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text(
            'اللي مالهاش اسم معروف: تتترجم بالمعنى (Nile Sport ← النيل الرياضية)، '
            'ولو مفيش معنى تتكتب بالنطق (Koky ← كوكي)',
          ),
          value: _transliterate,
          onChanged: (v) => setState(() => _transliterate = v),
        ),
        SectionTitle(
          'أقصى طول للاسم',
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              gradient: AppTheme.brandGradient,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '$_maxLen حرف',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Slider(
                  min: AppSettings.minNameLength.toDouble(),
                  max: _maxAllowed.toDouble(),
                  divisions: _maxAllowed - AppSettings.minNameLength,
                  value: _maxLen.toDouble(),
                  label: '$_maxLen',
                  onChanged: (v) => setState(() => _maxLen = v.round()),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    'كل ما تكبّر الرقم، الاسم بيطلع أطول وأوضح. مثال:',
                    style: TextStyle(color: Theme.of(context).hintColor),
                  ),
                ),
                const SizedBox(height: 8),
                _SampleRow(from: 'Al Jazeera HD', to: sample),
                _SampleRow(from: 'MBC Masr', to: sample2),
                if (widget.formatMaxChars < AppSettings.maxNameLength)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                    child: Text(
                      'الملف ده بيستحمل لحد ${widget.formatMaxChars} حرف بس.',
                      style: const TextStyle(color: AppTheme.amber, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreview(ArabizeReport report) {
    if (report.proposals.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.sentiment_satisfied_alt, size: 64, color: AppTheme.brand),
              const SizedBox(height: 12),
              Text(
                report.unchanged > 0
                    ? 'كل القنوات اللي نعرفها متعرّبة بالفعل 👌'
                    : 'مالقيناش قنوات نقدر نعرّبها في الاختيار ده.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (report.notFound.isNotEmpty) Text('${report.notFound.length} قناة مالقيناش لها اسم عربي.'),
            ],
          ),
        ),
      );
    }
    final allChosen = _chosen.length == report.proposals.length;
    final approximate = report.proposals.where((p) => p.approximate).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [
        Card(
          child: CheckboxListTile(
            value: allChosen,
            onChanged: (v) => setState(() {
              _chosen.clear();
              if (v == true) _chosen.addAll(report.proposals);
            }),
            title: Text(
              '${report.proposals.length} اسم جديد',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              'شيل علامة الصح من أي اسم مش عاجبك، أو دوس على القلم واكتب اسمك'
              '${_count(report, ArabizeSource.learned, 'من أسماءك')}'
              '${_count(report, ArabizeSource.online, 'من الإنترنت')}'
              '${_count(report, ArabizeSource.meaning, 'مترجم بالمعنى')}'
              '${_count(report, ArabizeSource.sound, 'بالنطق')}'
              '${report.notFound.isNotEmpty ? ' • ${report.notFound.length} ماتعرّبتش' : ''}',
            ),
          ),
        ),
        if (approximate.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() {
                final anyChosen = approximate.any(_chosen.contains);
                anyChosen ? _chosen.removeAll(approximate) : _chosen.addAll(approximate);
              }),
              icon: const Icon(Icons.rule),
              label: Text(
                approximate.any(_chosen.contains) ? 'شيل الأسماء التقريبية' : 'رجّع الأسماء التقريبية',
              ),
            ),
          ),
        const SizedBox(height: 8),
        for (final p in report.proposals)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Card(
              child: CheckboxListTile(
                value: _chosen.contains(p),
                onChanged: (v) => setState(() => v == true ? _chosen.add(p) : _chosen.remove(p)),
                contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 12),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        p.newName,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                    ),
                    if (p.source != ArabizeSource.dictionary) ...[
                      const SizedBox(width: 6),
                      _SourceBadge(p.source),
                    ],
                    const SizedBox(width: 6),
                    Text('${p.newName.length}', style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
                  ],
                ),
                subtitle: Text(
                  '${p.oldName}  •  ${widget.grouping.groupOf(p.channel)?.label ?? ''}',
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right,
                ),
                secondary: IconButton(
                  tooltip: 'عدّل الاسم',
                  icon: const Icon(Icons.edit_rounded),
                  color: AppTheme.brand,
                  onPressed: () => _editProposal(report, p),
                ),
              ),
            ),
          ),
        if (report.notFound.isNotEmpty)
          TextButton.icon(
            onPressed: () => setState(() => _showNotFound = !_showNotFound),
            icon: Icon(_showNotFound ? Icons.expand_less : Icons.expand_more),
            label: Text('القنوات اللي ماتعرّبتش (${report.notFound.length})'),
          ),
        if (_showNotFound)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              report.notFound.map((c) => c.name).join('  •  '),
              textDirection: TextDirection.ltr,
              style: TextStyle(color: Theme.of(context).hintColor),
            ),
          ),
      ],
    );
  }
}

class _SampleRow extends StatelessWidget {
  final String from;
  final String to;

  const _SampleRow({required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              to,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          const Icon(Icons.arrow_back, size: 16),
          const SizedBox(width: 6),
          Text(from, textDirection: TextDirection.ltr),
        ],
      ),
    );
  }
}

String _count(ArabizeReport r, ArabizeSource source, String label) {
  final n = r.proposals.where((p) => p.source == source).length;
  return n == 0 ? '' : ' • $n $label';
}

class _SourceBadge extends StatelessWidget {
  final ArabizeSource source;

  const _SourceBadge(this.source);

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (source) {
      ArabizeSource.dictionary => ('', AppTheme.green),
      ArabizeSource.learned => ('من أسماءك', AppTheme.purple),
      ArabizeSource.online => ('من الإنترنت', AppTheme.cyan),
      ArabizeSource.meaning => ('مترجم', AppTheme.brand),
      ArabizeSource.sound => ('نطق', AppTheme.amber),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .18),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800)),
    );
  }
}

class _SearchProgress extends StatelessWidget {
  final int done;
  final int total;

  const _SearchProgress({required this.done, required this.total});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'بندوّر على الأسماء الرسمية على الإنترنت... $done من $total',
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: total == 0 ? null : done / total,
          minHeight: 8,
          borderRadius: BorderRadius.circular(8),
        ),
      ],
    );
  }
}
