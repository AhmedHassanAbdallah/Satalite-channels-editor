import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/security/app_integrity.dart';
import '../core/update/app_update.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shows [child] unless the app is a changed copy signed by someone else
/// (`AppIntegrity`); then only a screen pointing to the original app.
class IntegrityGate extends StatefulWidget {
  final Widget child;
  final Future<bool> Function() check;

  const IntegrityGate({super.key, required this.child, this.check = AppIntegrity.check});

  @override
  State<IntegrityGate> createState() => _IntegrityGateState();
}

class _IntegrityGateState extends State<IntegrityGate> {
  bool _genuine = true;

  @override
  void initState() {
    super.initState();
    widget.check().then((ok) {
      if (mounted && !ok) setState(() => _genuine = false);
    });
  }

  @override
  Widget build(BuildContext context) => _genuine ? widget.child : const _NotOriginal();
}

class _NotOriginal extends StatelessWidget {
  const _NotOriginal();

  @override
  Widget build(BuildContext context) {
    final url = AppUpdate.fromPlayStore ? AppUpdate.playStoreUrl : AppUpdate.apkUrl;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const BrandLogo(size: 96),
                const SizedBox(height: 20),
                const Icon(Icons.gpp_bad_rounded, color: AppTheme.rose, size: 44),
                const SizedBox(height: 12),
                const Text(
                  'النسخة دي مش أرزقي سات الأصلي',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                const Text(
                  'التطبيق ده اتعدّل واتوقّع من حد تاني، وممكن يبوّظ ملفات الرسيفر. '
                  'امسحه ونزّل النسخة الأصلية.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, height: 1.6),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('نزّل النسخة الأصلية'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
