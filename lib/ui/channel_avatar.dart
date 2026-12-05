import 'package:flutter/material.dart';

import '../core/data/app_data_service.dart';
import '../core/logos/channel_logos.dart';
import 'theme.dart';

/// Channel logos, loaded once per app run.
class LogoStore {
  static final ValueNotifier<ChannelLogos?> logos = ValueNotifier(null);
  static Future<void>? _loading;

  static Future<void> ensureLoaded() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final dict = await AppDataService.loadDictionary();
      final l = await AppDataService.loadLogos(dictionary: dict);
      if (l.size > 0) logos.value = l;
    } catch (_) {
      // Initials are shown instead.
    }
  }
}

const List<Color> _palette = [
  AppTheme.brand,
  AppTheme.cyan,
  AppTheme.purple,
  AppTheme.amber,
  AppTheme.green,
  AppTheme.rose,
  Color(0xFF4F46E5),
  Color(0xFF0EA5E9),
];

/// Logo of a channel, or its first letter on a colour picked from the name.
class ChannelAvatar extends StatelessWidget {
  final String name;
  final double size;
  final bool selected;
  final bool isRadio;

  const ChannelAvatar({super.key, required this.name, this.size = 44, this.selected = false, this.isRadio = false});

  static String initial(String name) {
    var clean = name.replaceAll('ـ', '').trim();
    // "الجزيرة" → ج: the article would give every Arabic name the same letter.
    if (clean.startsWith('ال') && clean.length > 3) clean = clean.substring(2);
    for (final r in clean.runes) {
      final c = String.fromCharCode(r);
      if (RegExp(r'[A-Za-z0-9ء-ي]').hasMatch(c)) return c.toUpperCase();
    }
    return '•';
  }

  static Color colorFor(String name) {
    var h = 0;
    for (final c in name.replaceAll('ـ', '').toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x7FFFFFFF;
    }
    return _palette[h % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.3);
    if (selected) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: AppTheme.green, borderRadius: radius),
        child: const Icon(Icons.check_rounded, color: Colors.white),
      );
    }
    final color = colorFor(name);
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(gradient: AppTheme.toolGradient(color), borderRadius: radius),
      child: isRadio
          ? Icon(Icons.radio_rounded, color: Colors.white, size: size * 0.5)
          : Text(
              initial(name),
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: size * 0.42),
            ),
    );
    return ValueListenableBuilder<ChannelLogos?>(
      valueListenable: LogoStore.logos,
      builder: (context, logos, _) {
        final url = isRadio ? null : logos?.urlFor(name);
        if (url == null) return fallback;
        return Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.08),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: radius,
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Image.network(
            url,
            fit: BoxFit.contain,
            cacheWidth: (size * 3).round(),
            errorBuilder: (_, __, ___) => fallback,
            loadingBuilder: (_, child, progress) => progress == null ? child : fallback,
          ),
        );
      },
    );
  }
}
