import 'package:flutter/material.dart';

import '../core/library/daily_check.dart';
import '../core/settings/app_settings.dart';
import 'file_opener.dart';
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

  @override
  void initState() {
    super.initState();
    AppSettings.getMaxNameLength().then((v) {
      if (mounted) setState(() => _nameLength = v);
    });
    DailyCheck.isEnabled().then((v) {
      if (mounted) setState(() => _dailyCheck = v);
    });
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
            color: AppTheme.violet,
            title: 'افحص نوع ملف',
            subtitle: 'اعرف الملف ده لأي جهاز ومدعوم ولا لأ',
            onTap: () => pickAndInspect(context),
          ),
          const SectionTitle('الإعدادات'),
          if (_dailyCheck != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Card(
                child: SwitchListTile(
                  contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  secondary: const Icon(Icons.notifications_active_rounded, color: AppTheme.pink),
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
          const SectionTitle('نصايح قبل ما تحمّل الملف'),
          for (final (icon, text) in const [
            (Icons.backup_rounded, 'خلّي معاك نسخة من الملف الأصلي اللي سحبته من الرسيفر.'),
            (Icons.badge_rounded, 'رجّع الملف لاسمه الأصلي بالظبط قبل ما تحمّله، رسيفرات كتير مش بتقبل غيره.'),
            (Icons.usb_rounded, 'استخدم نفس الفلاشة ونفس الفولدر اللي الرسيفر طلّع فيه الملف.'),
            (Icons.science_rounded, 'ملفات الشاشات (إل جي وسامسونج) دعمها تجريبي، جرّب على حاجة بسيطة الأول.'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: AppTheme.violet, size: 22),
                  const SizedBox(width: 10),
                  Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Center(
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(gradient: AppTheme.brandGradient, borderRadius: BorderRadius.circular(18)),
                  child: const Icon(Icons.satellite_alt_rounded, color: Colors.white, size: 30),
                ),
                const SizedBox(height: 8),
                const Text('سات ماستر', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                Text('محرّر قنوات الرسيفرات والشاشات', style: TextStyle(color: hint)),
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
