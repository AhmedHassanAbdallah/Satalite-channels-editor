import 'package:flutter/material.dart';

import '../core/arabize/arabizer.dart';
import '../core/data/app_data_service.dart';
import '../core/tools/learned_names.dart';
import 'theme.dart';
import 'widgets.dart';

/// The personal dictionary: the Arabic names the user chose (by renaming a
/// channel or on the auto-arabize review), which auto-arabize uses before
/// the dictionary in every file.
class LearnedNamesScreen extends StatefulWidget {
  const LearnedNamesScreen({super.key});

  @override
  State<LearnedNamesScreen> createState() => _LearnedNamesScreenState();
}

class _LearnedNamesScreenState extends State<LearnedNamesScreen> {
  List<LearnedEntry>? _entries;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    await LearnedNames.instance.ensureLoaded();
    if (mounted) setState(() => _entries = LearnedNames.instance.entries);
  }

  Future<String?> _askName({required String title, String initial = '', String? note}) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (note != null) ...[
              Text(note, textDirection: TextDirection.ltr, style: TextStyle(color: Theme.of(ctx).hintColor)),
              const SizedBox(height: 8),
            ],
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 32,
              decoration: const InputDecoration(hintText: 'الاسم بالعربي'),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
  }

  Future<void> _edit(LearnedEntry e) async {
    final v = await _askName(title: 'عدّل الاسم', initial: e.arabic, note: e.names.join('  •  '));
    if (v == null || v.isEmpty || v == e.arabic) return;
    if (!await LearnedNames.instance.change(e.arabic, v)) {
      if (mounted) showAppSnack(context, 'اكتب الاسم بحروف عربية.');
      return;
    }
    await _reload();
  }

  Future<void> _delete(LearnedEntry e) async {
    await LearnedNames.instance.remove(e.arabic);
    await _reload();
    if (!mounted) return;
    showAppSnack(context, 'اتشال «${e.arabic}» من قاموسك');
  }

  Future<void> _add() async {
    final latin = TextEditingController();
    final arabic = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ضيف اسم لقاموسك'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: latin,
              autofocus: true,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(hintText: 'الاسم الإنجليزي (زي ما في الملف)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: arabic,
              maxLength: 32,
              decoration: const InputDecoration(hintText: 'الاسم العربي اللي عايزه'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ضيف')),
        ],
      ),
    );
    if (ok != true) return;
    ChannelNameDictionary? dict;
    try {
      dict = await AppDataService.loadDictionary();
    } catch (_) {}
    final kept = LearnedNames.instance.learn(latin.text.trim(), arabic.text.trim(), dictionary: dict);
    if (!mounted) return;
    if (!kept) {
      showAppSnack(context, 'اكتب الاسم الإنجليزي، والاسم الجديد بحروف عربية.');
      return;
    }
    // learn() saves after loading; give it a moment before reading back.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await _reload();
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تمسح القاموس كله؟'),
        content: const Text('كل الأسماء اللي اخترتها هتتشال، والتعريب هيرجع للقاموس العادي.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('سيبه')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('امسح')),
        ],
      ),
    );
    if (ok != true) return;
    await LearnedNames.instance.clear();
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final hint = Theme.of(context).hintColor;
    final q = _query.toLowerCase();
    final shown = entries == null
        ? const <LearnedEntry>[]
        : [
            for (final e in entries)
              if (q.isEmpty || e.arabic.contains(q) || e.names.any((n) => n.toLowerCase().contains(q))) e
          ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('قاموسي الشخصي'),
        actions: [
          if (entries != null && entries.isNotEmpty)
            IconButton(
              tooltip: 'امسح الكل',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: _clearAll,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('ضيف اسم'),
      ),
      body: entries == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
              children: [
                Text(
                  'الأسماء دي بتسبق القاموس في التعريب التلقائي لأي ملف: أي قناة اسمها الإنجليزي زي اللي هنا '
                  'بتاخد اسمك. بتتضاف لوحدها لما تغيّر اسم قناة لعربي، أو تعدّل اسم في «راجع الأسماء الجديدة».',
                  style: TextStyle(color: hint, height: 1.5),
                ),
                const SizedBox(height: 12),
                if (entries.isNotEmpty)
                  TextField(
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'دوّر...'),
                    onChanged: (v) => setState(() => _query = v.trim()),
                  ),
                const SizedBox(height: 12),
                if (entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 48),
                    child: Column(
                      children: [
                        const Icon(Icons.menu_book_rounded, size: 56, color: AppTheme.brand),
                        const SizedBox(height: 10),
                        Text('قاموسك لسه فاضي', style: TextStyle(color: hint, fontSize: 16)),
                      ],
                    ),
                  ),
                for (final e in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        contentPadding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
                        title: Text(e.arabic, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        subtitle: e.names.isEmpty
                            ? null
                            : Text(
                                e.names.join('  •  '),
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.right,
                                style: TextStyle(color: hint),
                              ),
                        onTap: () => _edit(e),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'عدّل',
                              icon: const Icon(Icons.edit_rounded, color: AppTheme.brand),
                              onPressed: () => _edit(e),
                            ),
                            IconButton(
                              tooltip: 'شيل',
                              icon: const Icon(Icons.delete_outline_rounded),
                              onPressed: () => _delete(e),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
