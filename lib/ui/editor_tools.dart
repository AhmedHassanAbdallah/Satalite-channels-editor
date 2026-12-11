import 'package:flutter/material.dart';

import '../core/categories/channel_categories.dart';
import '../core/models/receiver_database.dart';
import '../core/names/name_styler.dart';
import '../core/tools/export_check.dart';
import '../core/tools/monthly_update.dart';
import 'theme.dart';

/// Everything the editor can do to a whole list.
enum EditorTool {
  arabize,
  elongate,
  removeElongation,
  cleanNames,
  categories,
  masterOrder,
  matchFile,
  satellites,
  cleaner,
  favorites,
  transponders,
  masterList,
  onlineData,
  sortByName,
  duplicates,
  scrambled,
  clearFavorites,
  preview,
  verifyExport,
  merge,
  monthly,
  kingOfSat,
}

class _ToolInfo {
  final EditorTool tool;
  final IconData icon;
  final String title;
  final String hint;
  final Color color;

  const _ToolInfo(this.tool, this.icon, this.title, this.hint, this.color);
}

const List<(String, List<_ToolInfo>)> _sections = [
  (
    'بسرعة',
    [
      _ToolInfo(EditorTool.monthly, Icons.event_repeat_rounded, 'التحديث الشهري', 'إعداداتك بتتطبّق خطوة بخطوة',
          Color(0xFF4F46E5)),
      _ToolInfo(
          EditorTool.kingOfSat, Icons.travel_explore_rounded, 'قنوات ناقصة', 'من KingOfSat بتردداتها', AppTheme.green),
    ],
  ),
  (
    'الأسماء',
    [
      _ToolInfo(EditorTool.arabize, Icons.translate_rounded, 'تعريب تلقائي', 'الاسم الرسمي أو بالمعنى أو بالنطق',
          AppTheme.brand),
      _ToolInfo(EditorTool.elongate, Icons.format_textdirection_r_to_l_rounded, 'مطّ الأسماء',
          'كشيدة تملا الاسم: الجـــزيرة', AppTheme.purple),
      _ToolInfo(EditorTool.removeElongation, Icons.short_text_rounded, 'شيل المطّ', 'يرجّع الأسماء من غير كشيدة',
          AppTheme.cyan),
      _ToolInfo(EditorTool.cleanNames, Icons.spellcheck_rounded, 'تظبيط الأسماء', 'مسافات وحروف غريبة وكابيتال',
          AppTheme.green),
    ],
  ),
  (
    'الترتيب',
    [
      _ToolInfo(
          EditorTool.categories, Icons.category_rounded, 'حسب النوع', 'قرآن، أخبار، رياضة، أطفال…', AppTheme.amber),
      _ToolInfo(EditorTool.matchFile, Icons.compare_arrows_rounded, 'زي ملف تاني', 'خد ترتيب ملف من أي رسيفر',
          AppTheme.brand),
      _ToolInfo(EditorTool.masterOrder, Icons.auto_fix_high_rounded, 'من قائمتي', 'استورد قنوات وأقمار قائمتك الأساسية',
          AppTheme.purple),
      _ToolInfo(EditorTool.satellites, Icons.satellite_alt_rounded, 'الأقمار', 'ترتيب وتسمية الأقمار', AppTheme.cyan),
      _ToolInfo(
          EditorTool.sortByName, Icons.sort_by_alpha_rounded, 'بالاسم', 'العربي أ ← ي وبعده A ← Z', AppTheme.green),
      _ToolInfo(
          EditorTool.preview, Icons.live_tv_rounded, 'شكلها على الريسيفر', 'معاينة القايمة زي الشاشة', AppTheme.rose),
    ],
  ),
  (
    'القنوات والترددات',
    [
      _ToolInfo(
          EditorTool.cleaner, Icons.cleaning_services_rounded, 'تنظيف القنوات', 'قنوات تجريبية ومخلّة', AppTheme.rose),
      _ToolInfo(EditorTool.merge, Icons.merge_rounded, 'دمج أو تحويل ملف تاني',
          'من أي نوع: ضيف القنوات الناقصة، أو خلّي القايمة زيه', AppTheme.green),
      _ToolInfo(
          EditorTool.duplicates, Icons.copy_all_rounded, 'حذف المكرّر', 'نفس القناة على نفس التردد', AppTheme.purple),
      _ToolInfo(EditorTool.scrambled, Icons.lock_rounded, 'حذف المشفّر', 'القنوات اللي محتاجة كارت', AppTheme.brand),
      _ToolInfo(EditorTool.favorites, Icons.star_rounded, 'مفضلة تلقائية', 'كل قناة في مجموعة نوعها', AppTheme.amber),
      _ToolInfo(EditorTool.clearFavorites, Icons.star_border_rounded, 'إلغاء المفضلة', 'تفضّي كل مجموعات المفضلة',
          AppTheme.cyan),
      _ToolInfo(EditorTool.transponders, Icons.settings_input_antenna_rounded, 'ترددات ناقصة',
          'من الإنترنت أو تكتبها بنفسك', AppTheme.green),
      _ToolInfo(EditorTool.masterList, Icons.playlist_add_check_rounded, 'قائمتي الأساسية', 'جهّز ترتيبك المفضل',
          AppTheme.brand),
      _ToolInfo(EditorTool.onlineData, Icons.cloud_sync_rounded, 'تحديث البيانات', 'أسماء عربية وترددات النايل سات',
          AppTheme.cyan),
      _ToolInfo(EditorTool.verifyExport, Icons.verified_rounded, 'افحص الملف', 'نقرا الملف المتصدّر تاني قبل الحفظ',
          AppTheme.green),
    ],
  ),
];

/// Grid of all tools; returns the one picked.
Future<EditorTool?> showToolsHub(
  BuildContext context, {
  required bool favoritesSupported,
  bool scrambledKnown = true,
  bool mergeSupported = true,
}) {
  return showModalBottomSheet<EditorTool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const Text('كل الأدوات', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text('أي تغيير تقدر ترجّعه من الرسالة اللي بتظهر تحت.', style: TextStyle(color: Theme.of(ctx).hintColor)),
          for (final (title, tools) in _sections) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
              child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.55,
              children: [
                for (final t in tools)
                  _HubTile(
                    info: t,
                    enabled: switch (t.tool) {
                      EditorTool.favorites || EditorTool.clearFavorites => favoritesSupported,
                      EditorTool.scrambled => scrambledKnown,
                      EditorTool.merge => mergeSupported,
                      _ => true,
                    },
                    disabledHint: switch (t.tool) {
                      EditorTool.scrambled => 'النوع ده من الملفات مش بيقول مين المشفّر',
                      EditorTool.merge => 'متاح لصن بلص وتشيماكس',
                      _ => 'النوع ده من الملفات مالوش مفضلة',
                    },
                    onTap: () => Navigator.pop(ctx, t.tool),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

class _HubTile extends StatelessWidget {
  final _ToolInfo info;
  final bool enabled;
  final String disabledHint;
  final VoidCallback onTap;

  const _HubTile({required this.info, required this.enabled, required this.disabledHint, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: AppTheme.toolGradient(info.color),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(info.icon, color: Colors.white, size: 22),
                ),
                const Spacer(),
                Text(info.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                Text(
                  enabled ? info.hint : disabledHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Confirms a name style; for elongation also asks the target length.
/// Returns the target length (0 for the other styles) or null.
/// The elongation the user picked: [target] letters, width units or
/// ratio × 10, by [mode].
typedef NameStyleChoice = ({int target, ElongateMode mode});

Future<NameStyleChoice?> askNameStyle(
  BuildContext context,
  NameStyle style, {
  required int count,
  required int maxChars,
  required String sample,
}) {
  final min = 8.0 > maxChars ? maxChars.toDouble() : 8.0;
  var mode = ElongateMode.length;
  // One value per mode: letters, width units, ratio × 10.
  final values = {
    ElongateMode.length: (maxChars < 16 ? maxChars : 16).toDouble(),
    ElongateMode.width: 100.0,
    ElongateMode.ratio: 15.0,
  };
  (double, double) range(ElongateMode m) => switch (m) {
        ElongateMode.length => (min, maxChars.toDouble()),
        ElongateMode.width => (40, 200),
        ElongateMode.ratio => (11, 30),
      };
  final (title, body) = switch (style) {
    NameStyle.elongate => (
        'مطّ الأسماء العربي',
        'بنضيف كشيدة بين الحروف اللي بتتوصل (زي «الجـــزيرة»): لحد طول واحد، أو لحد ما الأسماء تبان بنفس '
            'العرض على شاشة الرسيفر، أو بنسبة من طول كل اسم.'
      ),
    NameStyle.removeElongation => (
        'شيل المطّ',
        'بنشيل الكشيدة («الجـــزيرة» ← «الجزيرة») والمسافات الزيادة من الأسماء.'
      ),
    NameStyle.clean => (
        'تظبيط الأسماء',
        'بنشيل المسافات الزيادة والحروف اللي مش بتظهر، ونحوّل الحروف الفارسي لعربي، '
            'والأسماء الإنجليزي الكابيتال تبقى أول حرف كبير بس.'
      ),
  };
  return showDialog<NameStyleChoice>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final preview = switch (style) {
          NameStyle.elongate => elongateName(sample, mode, values[mode]!.round(), max: maxChars),
          NameStyle.removeElongation => NameStyler.removeElongation(sample),
          NameStyle.clean => NameStyler.clean(sample),
        };
        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(body, style: const TextStyle(height: 1.6)),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Theme.of(ctx).colorScheme.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Text(sample, style: TextStyle(color: Theme.of(ctx).hintColor)),
                    const Icon(Icons.arrow_downward_rounded, size: 18),
                    Text(preview, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  ],
                ),
              ),
              if (style == NameStyle.elongate) ...[
                const SizedBox(height: 10),
                SegmentedButton<ElongateMode>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: ElongateMode.length, label: Text('طول واحد')),
                    ButtonSegment(value: ElongateMode.width, label: Text('عرض واحد')),
                    ButtonSegment(value: ElongateMode.ratio, label: Text('بنسبة')),
                  ],
                  selected: {mode},
                  onSelectionChanged: (v) => setLocal(() => mode = v.first),
                ),
                const SizedBox(height: 8),
                Text(switch (mode) {
                  ElongateMode.length => 'طول الاسم: ${values[mode]!.round()} حرف',
                  ElongateMode.width => 'العرض على الشاشة: ${values[mode]!.round()} (الاسم ده: '
                      '${NameStyler.displayWidth(preview)})',
                  ElongateMode.ratio => 'كل اسم يطوّل ${(values[mode]! / 10).toStringAsFixed(1)} مرة',
                }),
                Slider(
                  value: values[mode]!.clamp(range(mode).$1, range(mode).$2),
                  min: range(mode).$1,
                  max: range(mode).$2,
                  divisions: (range(mode).$2 - range(mode).$1).round().clamp(1, 160),
                  onChanged: (v) => setLocal(() => values[mode] = v),
                ),
              ],
              const SizedBox(height: 6),
              Text('هيتطبّق على $count قناة ظاهرة دلوقتي.', style: TextStyle(color: Theme.of(ctx).hintColor)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, (target: style == NameStyle.elongate ? values[mode]!.round() : 0, mode: mode)),
              child: const Text('طبّق'),
            ),
          ],
        );
      },
    ),
  );
}

/// Lets the user order and pick categories; returns the chosen order.
Future<List<String>?> askCategoryOrder(BuildContext context, List<Channel> channels) {
  final counts = ChannelCategories.counts(channels);
  final order = [...ChannelCategories.all];
  final on = {for (final c in order) c.id: (counts[c.id] ?? 0) > 0};
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Text('رتّب حسب النوع', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'اسحب الأنواع بالترتيب اللي يعجبك. القنوات اللي مالهاش نوع بتفضل بترتيبها في الآخر '
                  '(${counts[''] ?? 0} قناة).',
                  style: TextStyle(color: Theme.of(ctx).hintColor, height: 1.5),
                ),
              ),
              Flexible(
                child: ReorderableListView(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  onReorder: (a, b) => setLocal(() {
                    if (b > a) b--;
                    order.insert(b, order.removeAt(a));
                  }),
                  children: [
                    for (var i = 0; i < order.length; i++)
                      CheckboxListTile(
                        key: ValueKey(order[i].id),
                        value: on[order[i].id],
                        onChanged: (v) => setLocal(() => on[order[i].id] = v ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(order[i].label, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${counts[order[i].id] ?? 0} قناة'),
                        secondary: ReorderableDragStartListener(
                          index: i,
                          child: const Icon(Icons.drag_indicator_rounded),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, [
                    for (final c in order)
                      if (on[c.id] == true) c.id,
                  ]),
                  icon: const Icon(Icons.sort_rounded),
                  label: const Text('رتّب'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Explains the automatic favourites; returns whether to replace old groups.
Future<bool?> askFavorites(BuildContext context, List<String> groupNames) {
  var replace = false;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        icon: const Icon(Icons.star_rounded, color: AppTheme.amber, size: 40),
        title: const Text('مفضلة تلقائية'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'كل قناة نعرف نوعها هتتحط في مجموعة المفضلة بتاعته في الرسيفر:',
              style: TextStyle(height: 1.6),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final g in groupNames) Chip(label: Text(g), visualDensity: VisualDensity.compact)],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: replace,
              onChanged: (v) => setLocal(() => replace = v),
              title: const Text('امسح المفضلة القديمة الأول'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, replace), child: const Text('طبّق')),
        ],
      ),
    ),
  );
}

/// Shows the reference file; returns whether names are copied too.
Future<bool?> askMatchFile(BuildContext context, ReceiverDatabase ref) {
  var copyNames = false;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        icon: const Icon(Icons.compare_arrows_rounded, color: AppTheme.brand, size: 40),
        title: const Text('رتّب زي الملف ده'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ref.sourceFileName,
                textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('${ref.formatLabel}\n${ref.tvChannels.length} تلفزيون • ${ref.radioChannels.length} راديو',
                style: TextStyle(color: Theme.of(ctx).hintColor, height: 1.5)),
            const SizedBox(height: 10),
            const Text(
              'بنلاقي كل قناة بالتردد ورقم الخدمة، ولو مالقيناش بالاسم (حتى لو واحد عربي والتاني إنجليزي). '
              'القنوات اللي مالهاش مقابل بتفضل في الآخر.',
              style: TextStyle(height: 1.6),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: copyNames,
              onChanged: (v) => setLocal(() => copyNames = v),
              title: const Text('وخد الأسماء كمان'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, copyNames), child: const Text('رتّب')),
        ],
      ),
    ),
  );
}

/// Shows what reading the exported file back found. With [saving], returns
/// true when the user still wants the file.
Future<bool?> showExportCheck(BuildContext context, ExportCheck check, {required bool saving}) {
  final ok = check.ok;
  final clean = ok && check.warnings.isEmpty;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(
        clean ? Icons.verified_rounded : (ok ? Icons.info_rounded : Icons.error_rounded),
        color: clean ? AppTheme.green : (ok ? AppTheme.amber : AppTheme.rose),
        size: 40,
      ),
      title: Text(clean
          ? 'الملف سليم'
          : ok
              ? 'الملف سليم مع ملاحظات'
              : 'الملف فيه مشكلة'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            if (ok)
              Text(
                'قرينا الملف اللي هيتحفظ تاني ولقينا: ${check.tv} تلفزيون، ${check.radio} راديو، '
                '${check.satellites} قمر، ${check.transponders} تردد.',
                style: const TextStyle(height: 1.5),
              ),
            for (final e in check.errors)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('• $e', style: const TextStyle(color: AppTheme.rose, fontWeight: FontWeight.w700)),
              ),
            if (check.warnings.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('أسماء الملف مقدرش يشيلها زي ما هي:', style: TextStyle(fontWeight: FontWeight.w800)),
              for (final w in check.warnings) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $w')),
            ],
            if (!ok)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('ماتحمّلش الملف ده على الرسيفر، وخلّي معاك الملف الأصلي.'),
              ),
          ],
        ),
      ),
      actions: saving
          ? [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              FilledButton(
                style: ok ? null : FilledButton.styleFrom(backgroundColor: AppTheme.rose),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(ok ? 'كمّل الحفظ' : 'احفظه برضه'),
              ),
            ]
          : [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('تمام'))],
    ),
  );
}

enum MonthlyStep { apply, transponders, export }

/// The monthly routine: the saved recipe (changed here and saved for next
/// month) and the three steps. [done] marks steps already taken.
Future<MonthlyStep?> showMonthlySheet(
  BuildContext context,
  MonthlyRecipe recipe, {
  required int maxChars,
  required bool canAddTransponders,
  Set<MonthlyStep> done = const {},
}) {
  return showModalBottomSheet<MonthlyStep>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final hint = Theme.of(ctx).hintColor;
        Widget step(MonthlyStep s, String label, IconData icon) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
                onPressed: () {
                  recipe.save();
                  Navigator.pop(ctx, s);
                },
                icon: Icon(done.contains(s) ? Icons.check_circle_rounded : icon,
                    color: done.contains(s) ? AppTheme.green : null),
                label: Text(label),
              ),
            );
        final width = recipe.width.clamp(8, maxChars < 8 ? 8 : maxChars);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.85,
          maxChildSize: 0.95,
          builder: (ctx, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              const Text('التحديث الشهري', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text('افتح ملف الشهر الجديد واعمل الخطوات بالترتيب. إعداداتك بتتحفظ للشهر الجاي.',
                  style: TextStyle(color: hint, height: 1.5)),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: recipe.arabize,
                onChanged: (v) => setLocal(() => recipe.arabize = v ?? false),
                title: const Text('تعريب الأسماء الإنجليزي'),
                subtitle: const Text('بأسماءك والقاموس بس، من غير تخمين'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: recipe.elongate,
                onChanged: (v) => setLocal(() => recipe.elongate = v ?? false),
                title: const Text('مطّ الأسماء العربي لطول واحد'),
              ),
              if (recipe.elongate)
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: width.toDouble(),
                        min: 8,
                        max: (maxChars < 9 ? 9 : maxChars).toDouble(),
                        divisions: (maxChars < 9 ? 9 : maxChars) - 8,
                        label: '$width',
                        onChanged: (v) => setLocal(() => recipe.width = v.round()),
                      ),
                    ),
                    Text('$width حرف'),
                  ],
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: recipe.removeTest,
                onChanged: (v) => setLocal(() => recipe.removeTest = v ?? false),
                title: const Text('حذف القنوات التجريبية'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: recipe.removeAdult,
                onChanged: (v) => setLocal(() => recipe.removeAdult = v ?? false),
                title: const Text('حذف القنوات الإباحية'),
              ),
              const SizedBox(height: 6),
              const Text('الترتيب', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              SegmentedButton<MonthlySort>(
                segments: const [
                  ButtonSegment(value: MonthlySort.none, label: Text('زي ما هو')),
                  ButtonSegment(value: MonthlySort.byName, label: Text('بالاسم')),
                  ButtonSegment(value: MonthlySort.bySatellite, label: Text('بالأقمار')),
                ],
                selected: {recipe.sort},
                onSelectionChanged: (v) => setLocal(() => recipe.sort = v.first),
              ),
              const SizedBox(height: 12),
              step(MonthlyStep.apply, '1. طبّق الإعدادات دي على الملف', Icons.auto_fix_high_rounded),
              if (canAddTransponders)
                step(MonthlyStep.transponders, '2. دوّر على ترددات جديدة', Icons.settings_input_antenna_rounded),
              step(MonthlyStep.export, '${canAddTransponders ? 3 : 2}. افحص الملف واحفظه', Icons.ios_share_rounded),
              const SizedBox(height: 10),
              Text('راجع القايمة قبل ما تحمّلها على الرسيفر، وخلّي معاك الملف الأصلي.',
                  style: TextStyle(color: hint, fontSize: 12.5)),
            ],
          ),
        );
      },
    ),
  );
}
