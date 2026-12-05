import 'package:flutter/material.dart';

import 'theme.dart';

enum Guide { receiverType, pullFile }

/// Help pages: which receiver do I have, and how to get its channel file.
class GuideScreen extends StatelessWidget {
  final Guide guide;

  const GuideScreen({super.key, required this.guide});

  @override
  Widget build(BuildContext context) {
    final (title, sections) = switch (guide) {
      Guide.receiverType => ('كيف أعرف نوع ريسيفري؟', _receiverType),
      Guide.pullFile => ('كيف أسحب ملف القنوات؟', _pullFile),
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          for (final s in sections) _SectionCard(section: s),
        ],
      ),
    );
  }
}

class _Section {
  final IconData icon;
  final String title;
  final List<String> lines;

  /// Lines shown as they appear on the receiver screen (left to right).
  final List<String> codes;

  const _Section(this.icon, this.title, this.lines, [this.codes = const []]);
}

class _SectionCard extends StatelessWidget {
  final _Section section;

  const _SectionCard({required this.section});

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(section.icon, color: AppTheme.violet),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(section.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final l in section.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('• $l', style: const TextStyle(height: 1.5)),
              ),
            for (final c in section.codes)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: hint.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(c, textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: 'monospace')),
              ),
          ],
        ),
      ),
    );
  }
}

const _receiverType = [
  _Section(Icons.lightbulb_rounded, 'أسهل طريقة', [
    'افتح الملف اللي سحبته من الرسيفر بزرار «افحص نوع الملف»: التطبيق بيقرا محتوى الملف نفسه (مش اسمه) ويقولك نوعه.',
    'لو الملف مطابق لملف من «ملفات جاهزة»، الفحص بيقولك مجموعته بالظبط.',
    'الاسم والامتداد لوحدهم مش كفاية: ملفات بنفس الاسم ممكن تكون لأجهزة مختلفة.',
  ]),
  _Section(Icons.info_outline_rounded, 'من شاشة معلومات الجهاز', [
    'ادخل على «معلومات النظام» أو System Information في منيو الرسيفر، وبص على سطر H/W و S/W.',
    'HSP في أول H/W = فانيلا (HSP V1 الجديد، HSP V2 القديم والشعبي، HSP V3 = 2517).',
    'dvbs-1506g أو 1506t أو 1506tv = داكي 1506 (صن بلص).',
    'المالتي ستريم 2517 وستارنت G-Force و9000 الأبيض من عيلة DK/OTP V3.',
  ], [
    'H/W: HSP06TV1S8\nS/W: 206 7601+5370        ← فانيلا HSP',
    'H/W: dvbs-1506g-V1.0-OTP\nS/W: SCC V6.03.05     ← داكي 1506',
    'H/W: dvbs-1506tv-V1.0-OTP-S0\nPlatform: 1506TV   ← داكي 1506',
  ]),
  _Section(Icons.list_alt_rounded, 'عائلات صن بلص المعروفة', [
    'فانيلا القديم والشعبي: HSP V2 — فانيلا الجديد: HSP V1.',
    'الشعبي أبو منيو رمادي 702 و704: Gray Menu V1.',
    'باور ستار وأوميجا والأشباه: PUB/EVB Blue Menu V1 أو V2.',
    'رويال 999 وستارنت X5 والأشباه: PUB/EVB Blue Menu V1.',
    'داكي العادي 1506 و1507 و2507: DK/OTP V1، وفيه DK/OTP V2.',
    'مالتي ستريم 1 و2 و3: DK/OTP Multistream V1 و V2 و V3.',
    'كومبو 4M و8M و16M: ملفات كومبو (حجم سجل القناة أكبر).',
  ]),
  _Section(Icons.devices_other_rounded, 'باقي الأنواع اللي التطبيق بيفتحها', [
    'جي إكس (GX6605 و6605H وQmax/Salik): ملف .sdx أوله CDX.',
    'المنيو الذهبي (Gold Menu): ملف .bin فيه SIPSATA.',
    'تشيماكس: ملف .chl. توين: ملف .db. هاي سيليكون: channel_list.xml.',
    'شاشات LG: ملف GlobalClone00001.TLL، وسامسونج: ملف Channel_list_….zip.',
  ]),
  _Section(Icons.block_rounded, 'مش مدعوم', [
    'مونتاج (user_db.bin) ونوفاتك (DBN / SSU): صيغهم ماتأكدناش منها على ملفات حقيقية.',
    'نسخة الفلاش الكاملة (زي dump_all.bin) فيها السوفت كله مش القنوات بس.',
  ]),
];

const _pullFile = [
  _Section(Icons.warning_amber_rounded, 'قبل ما تبدأ', [
    'دي إرشادات عامة، وأسماء القوايم بتختلف من جهاز للتاني. راجع دليل جهازك.',
    'اسحب «القنوات» بس. ماتختارش تحديث السوفت ولا نسخة الفلاش الكاملة (ALL).',
    'خلّي نسخة من الملف الأصلي بره التطبيق، وماترجّعهوش إلا لنفس الموديل.',
  ]),
  _Section(Icons.usb_rounded, 'خطوات عامة بالفلاشة', [
    'ركّب فلاشة فاضية (FAT32) في الرسيفر.',
    'ادخل على قايمة USB أو الترقية Upgrade أو Backup، واختار حفظ القنوات (Channel / DB / USER) على الفلاشة.',
    'افتح الملف من التطبيق، عدّل، وصدّر الملف الجديد بنفس اسمه الأصلي.',
    'حطّه على نفس الفلاشة في نفس المكان، ومن نفس القايمة اختار تحميل القنوات.',
  ]),
  _Section(Icons.memory_rounded, 'أسماء الملفات المعروفة', [
    'صن بلص: غالباً db.bin أو اسم فيه نوع الجهاز، ومحتواه بيبدأ بـ db15.',
    'جي إكس: GX6605_HD_DatabaseV66.05.sdx وما يشبهه.',
    'لو الرسيفر طلّع ملف فيه ALL أو dump_all.bin، ده نسخة كاملة مش ملف قنوات.',
  ]),
  _Section(Icons.tv_rounded, 'الشاشات', [
    'LG: من إعدادات القنوات اختار «نسخ إلى USB» (Copy to USB)، هيطلع GlobalClone00001.TLL.',
    'سامسونج: من الإعدادات ← البث ← الإعدادات المتقدمة ← نقل قائمة القنوات ← تصدير إلى USB.',
  ]),
  _Section(Icons.verified_user_rounded, 'جوه التطبيق', [
    'الفحص قراية بس ومش بيغيّر الملف.',
    'التصدير بيعمل ملف جديد، وقبل الحفظ التطبيق بيقرا الملف الجديد تاني ويتأكد إن القنوات كلها فيه.',
    'ده مش ضمان إن الرسيفر هيقبله: جرّب وخلّي معاك الأصلي.',
  ]),
];
