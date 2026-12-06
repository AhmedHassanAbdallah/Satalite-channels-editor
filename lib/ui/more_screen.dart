import 'package:flutter/material.dart';

import 'package:url_launcher/url_launcher.dart';

import '../core/library/daily_check.dart';
import '../core/license/license.dart';
import '../core/settings/app_settings.dart';
import '../core/tools/learned_names.dart';
import '../core/update/app_update.dart';
import 'dish_screen.dart';
import 'file_opener.dart';
import 'guides_screen.dart';
import 'learned_names_screen.dart';
import 'license_screen.dart';
import 'master_list_screen.dart';
import 'online_data_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// Fourth tab: tools that work without an open file, settings and help.
class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  int? _nameLength;
  bool? _dailyCheck;
  int _learned = 0;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    AppSettings.getMaxNameLength().then((v) {
      if (mounted) setState(() => _nameLength = v);
    });
    DailyCheck.isEnabled().then((v) {
      if (mounted) setState(() => _dailyCheck = v);
    });
    LearnedNames.instance.ensureLoaded().then((_) {
      if (mounted) setState(() => _learned = LearnedNames.instance.count);
    });
  }

  Future<void> _push(Widget screen) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  Future<void> _checkUpdate() async {
    if (AppUpdate.fromPlayStore) {
      await launchUrl(Uri.parse(AppUpdate.playStoreUrl), mode: LaunchMode.externalApplication);
      return;
    }
    setState(() => _checkingUpdate = true);
    try {
      final r = await AppUpdate.latest();
      if (!mounted) return;
      if (!r.isNewer) {
        showAppSnack(context, 'عندك آخر نسخة (بناء ${AppUpdate.currentBuild}) 👌');
        return;
      }
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.system_update_rounded, color: AppTheme.green, size: 40),
          title: Text('نسخة جديدة: بناء ${r.build}'),
          content: SingleChildScrollView(
            child: Text(
              '${AppUpdate.currentBuild > 0 ? 'نسختك: بناء ${AppUpdate.currentBuild}\n\n' : ''}'
              '${r.notes.replaceAll(RegExp(r'#+ ?'), '').trim()}',
              style: const TextStyle(height: 1.5),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('بعدين')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نزّلها')),
          ],
        ),
      );
      if (go == true) await launchUrl(Uri.parse(AppUpdate.apkUrl), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) showAppSnack(context, 'مقدرناش نوصل للإنترنت، جرّب تاني.');
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  static String _licenseLine(LicenseStatus? s) {
    if (s == null) return 'رقم جهازك وكود التفعيل';
    final now = DateTime.now().toUtc();
    final c = s.code;
    return switch (s.state) {
      LicenseState.owner => 'إنت صاحب التطبيق • رقم جهازك ${s.device}',
      LicenseState.trial => 'فترة تجريبية • باقي ${s.trialDaysLeft} يوم',
      LicenseState.needCode || LicenseState.blocked => 'محتاج تفعيل',
      _ when c != null =>
        c.lifetime ? '${c.plan.title} • مدى الحياة' : '${c.plan.title} • ${licenseLeft(c.expires!, now)}',
      _ => 'رقم جهازك ${s.device}',
    };
  }

  Future<void> _openLearned() async {
    await _push(const LearnedNamesScreen());
    if (mounted) setState(() => _learned = LearnedNames.instance.count);
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return Scaffold(
      appBar: AppBar(title: const Text('المزيد')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const SectionTitle('أدوات'),
          _MoreTile(
            icon: Icons.playlist_add_check_rounded,
            color: AppTheme.amber,
            title: 'قائمتي الأساسية',
            subtitle: 'رتّب قنواتك مرة واحدة وطبّقها على أي رسيفر',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MasterListScreen())),
          ),
          _MoreTile(
            icon: Icons.cloud_sync_rounded,
            color: AppTheme.cyan,
            title: 'التحديث من الإنترنت',
            subtitle: 'أسماء عربية جديدة، فلاتر التنظيف، ترددات النايل سات واللوجوهات',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const OnlineDataScreen())),
          ),
          _MoreTile(
            icon: Icons.manage_search_rounded,
            color: AppTheme.brand,
            title: 'افحص نوع ملف',
            subtitle: 'اعرف الملف ده لأي جهاز ومدعوم ولا لأ',
            onTap: () => pickAndInspect(context),
          ),
          _MoreTile(
            icon: Icons.merge_rounded,
            color: AppTheme.green,
            title: 'دمج ملفين قنوات',
            subtitle: 'اختار ملفك وبعده ملف تاني من نفس النوع، والقنوات الناقصة تتضاف من غير تكرار',
            onTap: () => pickAndMerge(context),
          ),
          _MoreTile(
            icon: Icons.settings_input_antenna_rounded,
            color: AppTheme.purple,
            title: 'ضبط الطبق',
            subtitle: 'اتجاه الطبق وزاوية الميل وميل الـ LNB، وتوجيه بالبوصلة',
            onTap: () => _push(const DishScreen()),
          ),
          ValueListenableBuilder<LicenseStatus?>(
            valueListenable: License.current,
            builder: (context, s, _) => s?.state != LicenseState.owner
                ? const SizedBox.shrink()
                : _MoreTile(
                    icon: Icons.key_rounded,
                    color: AppTheme.amber,
                    title: 'إصدار أكواد التفعيل',
                    subtitle: 'اكتب رقم جهاز العميل واختار المدة: يوم، شهر، سنة…',
                    onTap: () => _push(const LicenseIssuerScreen()),
                  ),
          ),
          const SectionTitle('مساعدة'),
          _MoreTile(
            icon: Icons.help_center_rounded,
            color: AppTheme.cyan,
            title: 'كيف أعرف نوع ريسيفري؟',
            subtitle: 'من شاشة المعلومات أو من الملف نفسه',
            onTap: () => _push(const GuideScreen(guide: Guide.receiverType)),
          ),
          _MoreTile(
            icon: Icons.usb_rounded,
            color: AppTheme.amber,
            title: 'كيف أسحب ملف القنوات؟',
            subtitle: 'خطوات عامة بالفلاشة للرسيفرات والشاشات',
            onTap: () => _push(const GuideScreen(guide: Guide.pullFile)),
          ),
          const SectionTitle('الإعدادات'),
          ValueListenableBuilder<LicenseStatus?>(
            valueListenable: License.current,
            builder: (context, s, _) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                  leading: const Icon(Icons.verified_user_rounded, color: AppTheme.brand),
                  title: const Text('اشتراكي', style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(_licenseLine(s), style: TextStyle(color: hint, fontSize: 12.5)),
                  trailing: const Icon(Icons.chevron_left_rounded),
                  onTap: () => _push(const LicenseScreen()),
                ),
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('شكل التطبيق', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                  const SizedBox(height: 10),
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: AppSettings.themeMode,
                    builder: (context, mode, _) => SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(
                              value: ThemeMode.system,
                              icon: Icon(Icons.brightness_auto_rounded),
                              label: Text('تلقائي')),
                          ButtonSegment(
                              value: ThemeMode.light, icon: Icon(Icons.light_mode_rounded), label: Text('فاتح')),
                          ButtonSegment(
                              value: ThemeMode.dark, icon: Icon(Icons.dark_mode_rounded), label: Text('داكن')),
                        ],
                        selected: {mode},
                        onSelectionChanged: (s) => AppSettings.setThemeMode(s.first),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (_dailyCheck != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  secondary: const Icon(Icons.notifications_active_rounded, color: AppTheme.purple),
                  title: const Text('إشعار بالملفات الجديدة', style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    DailyCheck.supported ? 'فحص مرة في اليوم، وإشعار لما يتضاف ملف جاهز جديد' : 'متاح على أندرويد بس',
                    style: TextStyle(color: hint, fontSize: 12.5),
                  ),
                  value: _dailyCheck!,
                  onChanged: DailyCheck.supported
                      ? (v) async {
                          setState(() => _dailyCheck = v);
                          final allowed = await DailyCheck.setEnabled(v);
                          if (v && !allowed && context.mounted) {
                            showAppSnack(context, 'فعّل الإشعارات للتطبيق من إعدادات الموبايل علشان توصلك.');
                          }
                        }
                      : null,
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('أقصى طول لاسم القناة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                  Text(
                    'التعريب بيختار أطول اسم يناسب الطول ده (والرسيفر نفسه ليه حد أقصى).',
                    style: TextStyle(color: hint, fontSize: 12.5, height: 1.4),
                  ),
                  if (_nameLength != null)
                    Row(
                      children: [
                        Expanded(
                          child: Slider(
                            value: _nameLength!.toDouble(),
                            min: AppSettings.minNameLength.toDouble(),
                            max: AppSettings.maxNameLength.toDouble(),
                            divisions: AppSettings.maxNameLength - AppSettings.minNameLength,
                            label: '$_nameLength',
                            onChanged: (v) => setState(() => _nameLength = v.round()),
                            onChangeEnd: (v) => AppSettings.setMaxNameLength(v.round()),
                          ),
                        ),
                        SizedBox(
                          width: 40,
                          child: Text(
                            '$_nameLength',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
              leading: const Icon(Icons.menu_book_rounded, color: AppTheme.brand),
              title: const Text('قاموسي الشخصي', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(
                _learned == 0
                    ? 'أي اسم عربي تكتبه بإيدك بيتحفظ هنا ويسبق القاموس في التعريب'
                    : '$_learned اسم بيتستخدموا الأول في التعريب التلقائي',
                style: TextStyle(color: hint, fontSize: 12.5),
              ),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: _openLearned,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
              leading: const Icon(Icons.system_update_rounded, color: AppTheme.green),
              title: const Text('البحث عن تحديث للتطبيق', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(
                AppUpdate.fromPlayStore
                    ? 'من صفحة التطبيق على جوجل بلاي'
                    : AppUpdate.currentBuild > 0
                        ? 'نسختك: بناء ${AppUpdate.currentBuild}'
                        : 'آخر نسخة من صفحة الإصدارات',
                style: TextStyle(color: hint, fontSize: 12.5),
              ),
              trailing: _checkingUpdate
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.chevron_left_rounded),
              onTap: _checkingUpdate ? null : _checkUpdate,
            ),
          ),
          const SectionTitle('نصايح قبل ما تحمّل الملف'),
          for (final (icon, text) in const [
            (Icons.backup_rounded, 'خلّي معاك نسخة من الملف الأصلي اللي سحبته من الرسيفر.'),
            (Icons.badge_rounded, 'رجّع الملف لاسمه الأصلي بالظبط قبل ما تحمّله، رسيفرات كتير مش بتقبل غيره.'),
            (Icons.usb_rounded, 'استخدم نفس الفلاشة ونفس الفولدر اللي الرسيفر طلّع فيه الملف.'),
            (Icons.tv_rounded, 'ملفات الشاشات (إل جي وسامسونج): جرّب الملف المتعدّل وخلّي معاك الأصلي.'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: AppTheme.brand, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Center(
            child: Column(
              children: [
                const BrandLogo(size: 84),
                const SizedBox(height: 8),
                const Text('أرزقي سات', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                Text('محرّر قنوات الرسيفرات والشاشات', style: TextStyle(color: hint)),
                const SizedBox(height: 6),
                GestureDetector(
                  // The owner imports the key file that makes activation codes.
                  onLongPress: () => License.current.value?.state == LicenseState.owner
                      ? _push(const LicenseIssuerScreen())
                      : importOwnerKey(context),
                  child: Text(
                    '© ${DateTime.now().year} أرزقي سات. كل الحقوق محفوظة.',
                    style: TextStyle(color: hint, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _MoreTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    gradient: AppTheme.toolGradient(color),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(icon, color: Colors.white, size: 25),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_left_rounded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
