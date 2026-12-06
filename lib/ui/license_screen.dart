import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/license/license.dart';
import '../core/license/license_code.dart';
import 'theme.dart';
import 'widgets.dart';

/// "2027/01/05 9:00 م" in the phone's time.
String licenseDate(DateTime t) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '${l.year}/${two(l.month)}/${two(l.day)} $h:${two(l.minute)} ${l.hour < 12 ? 'ص' : 'م'}';
}

/// "باقي 5 أيام" / "باقي 7 ساعات".
String licenseLeft(DateTime end, DateTime now) {
  final d = end.difference(now);
  if (d.inHours < 48) return 'باقي ${d.inHours < 1 ? 'أقل من ساعة' : '${d.inHours} ساعة'}';
  return 'باقي ${d.inDays} يوم';
}

/// Checks the license at start, on resume and every 10 minutes; while the
/// app is locked a screen that cannot be closed sits on top of everything
/// (what was open underneath stays as it was).
class LicenseGate extends StatefulWidget {
  final Widget child;

  const LicenseGate({super.key, required this.child});

  @override
  State<LicenseGate> createState() => _LicenseGateState();
}

class _LicenseGateState extends State<LicenseGate> with WidgetsBindingObserver {
  Route<void>? _lock;
  Timer? _timer;
  DateTime _lastOnline = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    License.current.addListener(_apply);
    License.refresh(online: true);
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => License.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    License.current.removeListener(_apply);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final online = DateTime.now().difference(_lastOnline) > const Duration(hours: 1);
    if (online) _lastOnline = DateTime.now();
    License.refresh(online: online);
  }

  void _apply() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final locked = License.current.value?.locked ?? false;
      final nav = Navigator.of(context, rootNavigator: true);
      if (locked && _lock == null) {
        final route = MaterialPageRoute<void>(builder: (_) => const _LockScreen(), fullscreenDialog: true);
        _lock = route;
        nav.push(route).whenComplete(() {
          if (_lock == route) _lock = null;
        });
      } else if (!locked && _lock != null) {
        final route = _lock!;
        _lock = null;
        if (route.isActive) nav.removeRoute(route);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _LockScreen extends StatelessWidget {
  const _LockScreen();

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: const Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 24, 18, 24),
            child: Column(
              children: [
                BrandLogo(size: 84),
                SizedBox(height: 10),
                Text('أرزقي سات', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                SizedBox(height: 16),
                LicensePanel(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "اشتراكي" from the More tab.
class LicenseScreen extends StatelessWidget {
  const LicenseScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('اشتراكي')),
        body: const SingleChildScrollView(padding: EdgeInsets.fromLTRB(16, 8, 16, 24), child: LicensePanel()),
      );
}

/// State, device number and the code field (lock screen and "اشتراكي").
class LicensePanel extends StatefulWidget {
  const LicensePanel({super.key});

  @override
  State<LicensePanel> createState() => _LicensePanelState();
}

class _LicensePanelState extends State<LicensePanel> {
  final _code = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (License.current.value == null) License.refresh();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => _code.text = d!.text!.trim());
  }

  Future<void> _activate() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final err = await License.activate(_code.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
    if (err == null) {
      _code.clear();
      final c = License.current.value?.code;
      showAppSnack(
          context,
          c == null
              ? 'اتفعّل ✅'
              : c.lifetime
                  ? 'اتفعّل مدى الحياة ✅'
                  : 'اتفعّل لحد ${licenseDate(c.expires!)} ✅');
    }
  }

  Uri? _contactUri(String contact, String device) {
    var c = contact.trim();
    if (c.isEmpty) return null;
    final digits = c.replaceAll(RegExp(r'[^0-9]'), '');
    if (!c.contains('://') && digits.length >= 8) c = 'https://wa.me/$digits';
    if (!c.contains('://')) c = 'https://$c';
    final uri = Uri.tryParse(c);
    if (uri == null) return null;
    if ((uri.host == 'wa.me' || uri.host.endsWith('whatsapp.com')) && !uri.queryParameters.containsKey('text')) {
      return uri
          .replace(queryParameters: {...uri.queryParameters, 'text': 'عايز كود تفعيل أرزقي سات. رقم جهازي: $device'});
    }
    return uri;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LicenseStatus?>(
      valueListenable: License.current,
      builder: (context, s, _) {
        if (s == null) return const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator());
        final contact = _contactUri(s.config.contact, s.device);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _StateCard(status: s),
            const SizedBox(height: 14),
            _DeviceCard(device: s.device),
            if (s.state != LicenseState.blocked && s.state != LicenseState.owner) ...[
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(s.code == null ? 'كود التفعيل' : 'تجديد الاشتراك',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      const SizedBox(height: 4),
                      Text('الصق الكود اللي وصلك كله.',
                          style: TextStyle(color: Theme.of(context).hintColor, fontSize: 13)),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _code,
                        minLines: 2,
                        maxLines: 4,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'M7X…',
                          errorText: _error,
                          errorMaxLines: 3,
                          suffixIcon: IconButton(
                            tooltip: 'لصق',
                            icon: const Icon(Icons.content_paste_rounded),
                            onPressed: _paste,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.icon(
                        onPressed: _busy ? null : _activate,
                        icon: _busy
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.verified_rounded),
                        label: const Text('فعّل'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (contact != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => launchUrl(contact, mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.chat_rounded),
                label:
                    Text(s.config.contactName.isEmpty ? 'اطلب كود من المطوّر' : 'اطلب كود من ${s.config.contactName}'),
              ),
            ],
            if (s.locked) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => License.refresh(online: true),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('حدّث'),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _StateCard extends StatelessWidget {
  final LicenseStatus status;

  const _StateCard({required this.status});

  @override
  Widget build(BuildContext context) {
    final s = status;
    final now = DateTime.now().toUtc();
    final (IconData icon, Color color, String title, String sub) = switch (s.state) {
      LicenseState.owner => (
          Icons.workspace_premium_rounded,
          AppTheme.amber,
          'إنت صاحب التطبيق',
          'مفتاح الأكواد على الموبايل ده.'
        ),
      LicenseState.open => (
          Icons.lock_open_rounded,
          AppTheme.green,
          s.code != null ? '${s.code!.plan.title} • مفعّل' : 'التطبيق مفتوح',
          s.code == null
              ? 'مش محتاج كود دلوقتي.'
              : s.code!.lifetime
                  ? 'مدى الحياة'
                  : 'لحد ${licenseDate(s.code!.expires!)}',
        ),
      LicenseState.active => (
          Icons.verified_rounded,
          AppTheme.green,
          '${s.code!.plan.title} • مفعّل',
          s.code!.lifetime
              ? 'مدى الحياة'
              : 'لحد ${licenseDate(s.code!.expires!)} • ${licenseLeft(s.code!.expires!, now)}',
        ),
      LicenseState.trial => (
          Icons.hourglass_top_rounded,
          AppTheme.cyan,
          'فترة تجريبية',
          'باقي ${s.trialDaysLeft} يوم. بعدها هتحتاج كود تفعيل.',
        ),
      LicenseState.needCode => (
          Icons.lock_rounded,
          AppTheme.brand,
          s.expired != null ? 'الاشتراك خلص' : 'التطبيق محتاج تفعيل',
          s.config.message.isNotEmpty
              ? s.config.message
              : s.expired != null
                  ? '${s.expired!.plan.title} خلص في ${licenseDate(s.expired!.expires!)}. ابعت رقم جهازك للمطوّر عشان تجدّد.'
                  : s.revoked
                      ? 'الاشتراك اتلغى. ابعت رقم جهازك للمطوّر.'
                      : 'الفترة التجريبية خلصت. ابعت رقم جهازك للمطوّر وهيبعتلك كود تفعيل (يومي أو شهري أو سنوي).',
        ),
      LicenseState.blocked => (
          Icons.block_rounded,
          AppTheme.rose,
          'التطبيق موقوف على الجهاز ده',
          s.config.message.isNotEmpty ? s.config.message : 'كلّم المطوّر.',
        ),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration:
                  BoxDecoration(gradient: AppTheme.toolGradient(color), borderRadius: BorderRadius.circular(16)),
              child: Icon(icon, color: Colors.white, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                  const SizedBox(height: 4),
                  Text(sub, style: const TextStyle(height: 1.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final String device;

  const _DeviceCard({required this.device});

  @override
  Widget build(BuildContext context) {
    return GradientCard(
      padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('رقم جهازك', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                SelectableText(
                  device,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 2,
                      fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'نسخ',
            color: Colors.white,
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: device));
              showAppSnack(context, 'اتنسخ رقم الجهاز');
            },
          ),
          IconButton(
            tooltip: 'ابعته',
            color: Colors.white,
            icon: const Icon(Icons.share_rounded),
            onPressed: () => SharePlus.instance.share(ShareParams(text: 'رقم جهازي في أرزقي سات: $device')),
          ),
        ],
      ),
    );
  }
}

/// Imports the owner's key file (hidden: long press on the © line).
Future<void> importOwnerKey(BuildContext context) async {
  final file = await FilePicker.pickFile();
  if (file == null) return;
  final ok = await License.importOwnerKey(await file.readAsBytes());
  if (!context.mounted) return;
  if (!ok) {
    showAppSnack(context, 'الملف ده مش مفتاح أكواد أرزقي سات.');
    return;
  }
  showAppSnack(context, 'المفتاح اتحفظ. تقدر تعمل أكواد من «إصدار أكواد التفعيل».');
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LicenseIssuerScreen()));
}

/// The owner makes a code for a device number.
class LicenseIssuerScreen extends StatefulWidget {
  const LicenseIssuerScreen({super.key});

  @override
  State<LicenseIssuerScreen> createState() => _LicenseIssuerScreenState();
}

class _LicenseIssuerScreenState extends State<LicenseIssuerScreen> {
  final _device = TextEditingController();
  final _days = TextEditingController(text: '10');
  LicensePlan _plan = LicensePlan.month;
  IssuedCode? _made;
  List<IssuedCode> _history = [];
  String? _deviceError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _device.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final h = await License.issued();
    if (mounted) setState(() => _history = h);
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final t = d?.text;
    if (t == null) return;
    final m = RegExp(r'[A-Za-z2-7]{4}-?[A-Za-z2-7]{4}').firstMatch(t);
    setState(() => _device.text = m?.group(0)?.toUpperCase() ?? t.trim());
  }

  Future<void> _make() async {
    final device = LicenseCodes.normalizeDevice(_device.text);
    final days = int.tryParse(_days.text.trim()) ?? 0;
    setState(() => _deviceError = device == null ? 'رقم الجهاز 8 حروف وأرقام زي K3ZA-BZPW' : null);
    if (device == null) return;
    if (_plan == LicensePlan.days && (days < 1 || days > 36500)) {
      showAppSnack(context, 'اكتب عدد الأيام.');
      return;
    }
    final made = await License.issue(device, _plan, days: days);
    if (!mounted) return;
    setState(() => _made = made);
    _load();
  }

  String _shareText(IssuedCode c) => 'كود تفعيل أرزقي سات (${c.plan.title})\nرقم الجهاز: ${c.device}\n'
      '${c.expires == null ? 'مدى الحياة' : 'لحد ${licenseDate(c.expires!)}'}\n\n${c.code}';

  Future<void> _removeKey() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تشيل المفتاح من الموبايل ده؟'),
        content: const Text(
            'مش هتقدر تعمل أكواد من هنا تاني غير لما تستورد ملف المفتاح. الأكواد اللي اتعملت شغالة زي ما هي.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('لا')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('شيله')),
        ],
      ),
    );
    if (ok != true) return;
    await License.removeOwnerKey();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final hint = Theme.of(context).hintColor;
    return Scaffold(
      appBar: AppBar(
        title: const Text('إصدار أكواد التفعيل'),
        actions: [
          IconButton(tooltip: 'شيل المفتاح', icon: const Icon(Icons.key_off_rounded), onPressed: _removeKey),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          TextField(
            controller: _device,
            textDirection: TextDirection.ltr,
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 20, letterSpacing: 2),
            decoration: InputDecoration(
              labelText: 'رقم جهاز العميل',
              hintText: 'K3ZA-BZPW',
              errorText: _deviceError,
              suffixIcon: IconButton(tooltip: 'لصق', icon: const Icon(Icons.content_paste_rounded), onPressed: _paste),
            ),
          ),
          const SectionTitle('المدة'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in LicensePlan.values)
                ChoiceChip(label: Text(p.label), selected: _plan == p, onSelected: (_) => setState(() => _plan = p)),
            ],
          ),
          if (_plan == LicensePlan.days) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _days,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'عدد الأيام'),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _make, icon: const Icon(Icons.key_rounded), label: const Text('اعمل الكود')),
          if (_made != null) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('${_made!.plan.title} • ${_made!.device}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(_made!.expires == null ? 'مدى الحياة' : 'لحد ${licenseDate(_made!.expires!)}',
                        style: TextStyle(color: hint)),
                    const SizedBox(height: 8),
                    SelectableText(_made!.code,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Clipboard.setData(ClipboardData(text: _made!.code));
                              showAppSnack(context, 'اتنسخ الكود');
                            },
                            icon: const Icon(Icons.copy_rounded),
                            label: const Text('نسخ'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => SharePlus.instance.share(ShareParams(text: _shareText(_made!))),
                            icon: const Icon(Icons.share_rounded),
                            label: const Text('ابعته'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_history.isNotEmpty) const SectionTitle('الأكواد اللي عملتها'),
          for (final c in _history.take(50))
            Card(
              child: ListTile(
                title: Text('${c.device} • ${c.plan.label}',
                    textDirection: TextDirection.rtl, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  'اتعمل ${licenseDate(c.made)}\n${c.expires == null ? 'مدى الحياة' : 'لحد ${licenseDate(c.expires!)}'}',
                  style: TextStyle(color: hint, fontSize: 12.5),
                ),
                isThreeLine: true,
                trailing: IconButton(
                  tooltip: 'ابعته تاني',
                  icon: const Icon(Icons.share_rounded),
                  onPressed: () => SharePlus.instance.share(ShareParams(text: _shareText(c))),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
