import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/arabize/arabizer.dart';
import '../core/data/app_data_service.dart';
import '../core/models/receiver_database.dart';
import '../core/settings/app_settings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Auto-Arabization: pick satellites and name length, preview, then apply.
/// Pops `true` when names were changed.
class ArabizeScreen extends StatefulWidget {
  final ReceiverDatabase db;
  final int formatMaxChars;

  const ArabizeScreen({super.key, required this.db, required this.formatMaxChars});

  @override
  State<ArabizeScreen> createState() => _ArabizeScreenState();
}

class _ArabizeScreenState extends State<ArabizeScreen> {
  ChannelNameDictionary? _dict;
  String? _loadError;
  int _maxLen = AppSettings.defaultNameLength;
  bool _allSatellites = true;
  final Set<int> _selectedSats = {};
  bool _includeRadio = true;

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

  /// (satellite id, name, channel count), including "unknown" when needed.
  List<(int, String, int)> _satelliteGroups() {
    final counts = <int, int>{};
    for (final ch in widget.db.allChannels) {
      final id = widget.db.satelliteOfChannel(ch)?.id ?? unknownSatelliteId;
      counts[id] = (counts[id] ?? 0) + 1;
    }
    final groups = <(int, String, int)>[];
    for (final s in widget.db.satellites) {
      final n = counts[s.id] ?? 0;
      if (n > 0) groups.add((s.id, s.name.isEmpty ? 'قمر ${s.id + 1}' : s.name, n));
    }
    final unknown = counts[unknownSatelliteId] ?? 0;
    if (unknown > 0) groups.add((unknownSatelliteId, 'قمر غير محدد', unknown));
    return groups;
  }

  void _preview() {
    final dict = _dict;
    if (dict == null) return;
    if (!_allSatellites && _selectedSats.isEmpty) {
      showAppSnack(context, 'اختار قمر واحد على الأقل');
      return;
    }
    AppSettings.setMaxNameLength(_maxLen);
    final report = Arabizer(dict).propose(
      db: widget.db,
      maxLength: _maxLen,
      satelliteIds: _allSatellites ? null : {..._selectedSats},
      includeRadio: _includeRadio,
    );
    setState(() {
      _report = report;
      _chosen
        ..clear()
        ..addAll(report.proposals);
      _showNotFound = false;
    });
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
                    ? FilledButton.icon(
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
                  for (final g in groups)
                    FilterChip(
                      label: Text('${g.$2}  (${g.$3})'),
                      selected: _selectedSats.contains(g.$1),
                      onSelected: (v) => setState(() {
                        v ? _selectedSats.add(g.$1) : _selectedSats.remove(g.$1);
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
              const Icon(Icons.sentiment_satisfied_alt, size: 64, color: AppTheme.violet),
              const SizedBox(height: 12),
              Text(
                report.unchanged > 0
                    ? 'كل القنوات اللي نعرفها متعرّبة بالفعل 👌'
                    : 'مالقيناش قنوات نقدر نعرّبها في الاختيار ده.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (report.notFound.isNotEmpty)
                Text('${report.notFound.length} قناة مش موجودة في القاموس لسه.'),
            ],
          ),
        ),
      );
    }
    final allChosen = _chosen.length == report.proposals.length;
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
              'شيل علامة الصح من أي اسم مش عاجبك'
              '${report.notFound.isNotEmpty ? ' • ${report.notFound.length} قناة مش في القاموس' : ''}',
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
                title: Text(
                  p.newName,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                subtitle: Text(
                  '${p.oldName}${p.satelliteName != null ? '  •  ${p.satelliteName}' : ''}',
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.right,
                ),
                secondary: Text(
                  '${p.newName.length}',
                  style: TextStyle(color: Theme.of(context).hintColor),
                ),
              ),
            ),
          ),
        if (report.notFound.isNotEmpty)
          TextButton.icon(
            onPressed: () => setState(() => _showNotFound = !_showNotFound),
            icon: Icon(_showNotFound ? Icons.expand_less : Icons.expand_more),
            label: Text('القنوات اللي مش في القاموس (${report.notFound.length})'),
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
