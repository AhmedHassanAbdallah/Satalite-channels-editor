import 'package:flutter/material.dart';

import '../core/data/app_config.dart';
import '../core/library/file_library.dart';
import '../plugins/registry.dart';
import 'dish_screen.dart';
import 'file_opener.dart';
import 'guides_screen.dart';
import 'library_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// First tab: open a file, recent files and what the app supports.
class HomeScreen extends StatefulWidget {
  /// Switches the shell to another tab (1 = my files, 2 = ready files).
  final ValueChanged<int> onGoToTab;

  const HomeScreen({super.key, required this.onGoToTab});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<LibraryEntry> _recent = const [];
  AppBanner? _banner;

  @override
  void initState() {
    super.initState();
    libraryRevision.addListener(_load);
    _load();
    AppConfig.banner(onChange: (b) {
      if (mounted) setState(() => _banner = b);
    }).then((b) {
      if (mounted && _banner == null) setState(() => _banner = b);
    });
  }

  @override
  void dispose() {
    libraryRevision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final all = await FileLibrary.instance.list();
    if (mounted) setState(() => _recent = all.take(3).toList());
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (_banner != null) ...[_BannerCard(banner: _banner!), const SizedBox(height: 12)],
        _Hero(onOpen: () => pickAndOpen(context), onInspect: () => pickAndInspect(context)),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _ShortcutCard(
                icon: Icons.folder_special_rounded,
                color: AppTheme.amber,
                title: 'ملفاتي',
                subtitle: 'اللي فتحته وعدّلته',
                onTap: () => widget.onGoToTab(1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ShortcutCard(
                icon: Icons.cloud_download_rounded,
                color: AppTheme.cyan,
                title: 'ملفات جاهزة',
                subtitle: 'لكل موديل ريسيفر',
                onTap: () => widget.onGoToTab(2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _ShortcutCard(
                icon: Icons.merge_rounded,
                color: AppTheme.green,
                title: 'دمج ملفين',
                subtitle: 'من غير تكرار',
                onTap: () => pickAndMerge(context),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _ShortcutCard(
                icon: Icons.settings_input_antenna_rounded,
                color: AppTheme.purple,
                title: 'ضبط الطبق',
                subtitle: 'اتجاه وميل وبوصلة',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DishScreen())),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const GuideScreen(guide: Guide.receiverType))),
              icon: const Icon(Icons.help_center_rounded, size: 20),
              label: const Text('كيف أعرف نوع ريسيفري؟'),
            ),
            TextButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const GuideScreen(guide: Guide.pullFile))),
              icon: const Icon(Icons.usb_rounded, size: 20),
              label: const Text('كيف أسحب ملف القنوات؟'),
            ),
          ],
        ),
        if (_recent.isNotEmpty) ...[
          SectionTitle(
            'آخر الملفات',
            trailing: TextButton(onPressed: () => widget.onGoToTab(1), child: const Text('الكل')),
          ),
          for (final e in _recent)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LibraryTile(entry: e, onTap: () => openLibraryEntry(context, e)),
            ),
        ],
        const SectionTitle('الأجهزة المدعومة'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.6,
          children: [for (final f in receiverFamilies) _FamilyCard(family: f)],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Icon(Icons.shield_rounded, color: hint, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'التطبيق بيعدّل الأجزاء اللي غيّرتها بس ويسيب باقي الملف زي ما هو. '
                'برضه خلّي معاك نسخة من الملف الأصلي.',
                style: TextStyle(color: hint, height: 1.5, fontSize: 13),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  final VoidCallback onOpen;
  final VoidCallback onInspect;

  const _Hero({required this.onOpen, required this.onInspect});

  @override
  Widget build(BuildContext context) {
    return GradientCard(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          PositionedDirectional(
            end: -18,
            top: -26,
            child: Icon(Icons.satellite_alt_rounded, size: 130, color: Colors.white.withValues(alpha: 0.1)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const BrandLogo(size: 54),
                  const SizedBox(width: 12),
                  const Text(
                    'أرزقي سات',
                    style: TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'رتّب قنوات رسيفرك، عرّبها، ونضّفها في دقايق 🚀',
                style: TextStyle(color: Colors.white, fontSize: 16.5, height: 1.5),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppTheme.brand,
                    minimumSize: const Size(0, 58),
                  ),
                  onPressed: onOpen,
                  icon: const Icon(Icons.folder_open_rounded, size: 26),
                  label: const Text('افتح ملف القنوات', style: TextStyle(fontSize: 18)),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 44)),
                  onPressed: onInspect,
                  icon: const Icon(Icons.manage_search_rounded),
                  label: const Text('مش عارف نوع الملف؟ افحصه', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShortcutCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ShortcutCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: AppTheme.toolGradient(color),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12),
                    ),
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

class _FamilyCard extends StatelessWidget {
  final ReceiverFamily family;

  const _FamilyCard({required this.family});

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.brand.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    family.extensions,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: AppTheme.brand, fontWeight: FontWeight.w800, fontSize: 12),
                  ),
                ),
                const Spacer(),
                if (family.experimental)
                  const Tooltip(
                    message: 'تجريبي',
                    child: Icon(Icons.science_rounded, color: AppTheme.amber, size: 18),
                  ),
              ],
            ),
            const Spacer(),
            Text(
              family.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
            ),
            Text(
              family.subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: hint, fontSize: 11.5, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}

/// The message set in app_config.json (see [AppConfig]).
class _BannerCard extends StatelessWidget {
  final AppBanner banner;

  const _BannerCard({required this.banner});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.brand.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          Text(banner.text,
              textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
          if (banner.sub.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(banner.sub,
                  textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).hintColor, fontSize: 12)),
            ),
        ],
      ),
    );
  }
}
