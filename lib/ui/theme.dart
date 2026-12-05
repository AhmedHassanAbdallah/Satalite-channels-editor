import 'package:flutter/material.dart';

/// Visual identity of أرزقي سات (Arzoqi Sat): Tajawal font, purple →
/// raspberry → tangerine brand gradient on night purple, rounded cards.
/// The logo is drawn by `tool/brand/logo.js` with the same colours.
class AppTheme {
  static const Color brand = Color(0xFFE11D74); // raspberry
  static const Color purple = Color(0xFF7C3AED);
  static const Color plum = Color(0xFF5B1AB8);
  static const Color tangerine = Color(0xFFFF7A1A);
  static const Color sun = Color(0xFFFFC83D);
  static const Color night = Color(0xFF1C0A3E);
  static const Color cyan = Color(0xFF0FB5C9);
  static const Color amber = Color(0xFFF59E0B);
  static const Color green = Color(0xFF10B981);
  static const Color rose = Color(0xFFF43F5E);

  static const LinearGradient brandGradient = LinearGradient(
    colors: [plum, brand, tangerine],
    stops: [0, 0.6, 1],
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
  );

  static LinearGradient toolGradient(Color c) => LinearGradient(
        colors: [c, Color.lerp(c, Colors.white, 0.25)!],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness b) {
    final isDark = b == Brightness.dark;
    final scheme = ColorScheme.fromSeed(
      seedColor: brand,
      brightness: b,
      primary: isDark ? const Color(0xFFFF6FAE) : brand,
      onPrimary: isDark ? const Color(0xFF3D0020) : Colors.white,
      secondary: isDark ? const Color(0xFFFFA05C) : const Color(0xFFE8650A),
      tertiary: isDark ? const Color(0xFFB794FF) : plum,
      surface: isDark ? const Color(0xFF120A24) : const Color(0xFFFCF7FB),
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: b,
      fontFamily: 'Tajawal',
      scaffoldBackgroundColor: scheme.surface,
    );
    final radius = BorderRadius.circular(18);
    return base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: 'Tajawal'),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Tajawal',
          fontWeight: FontWeight.w800,
          fontSize: 20,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? const Color(0xFF1E1236) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: radius),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1E1236) : Colors.white,
        border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(
            fontFamily: 'Tajawal',
            fontWeight: FontWeight.w700,
            fontSize: 16,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(fontFamily: 'Tajawal', fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        contentTextStyle: const TextStyle(fontFamily: 'Tajawal', fontSize: 15),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        elevation: 0,
        backgroundColor: isDark ? const Color(0xFF180E2E) : Colors.white,
        indicatorColor: scheme.primary.withValues(alpha: isDark ? 0.28 : 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontFamily: 'Tajawal',
            fontSize: 12.5,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w500,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }
}
