import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Royal-blue brand (#0A5CB2) matching the owner's LinkedIn banner/photo.
const brandBlue = Color(0xFF0A5CB2);
const brandDeep = Color(0xFF034795);

/// Light/dark choice, toggled from the digest AppBar. Manual Riverpod
/// provider (no code generation), kept separate from the digest
/// controller so theme state never touches digest state.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.light;

  void toggle() =>
      state = state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
}

final themeModeProvider =
    NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

/// [fontFamily] exists for the golden tests, which load real Roboto so
/// the renders double as demo screenshots; production uses the
/// platform default.
ThemeData buildTheme({
  Brightness brightness = Brightness.light,
  String? fontFamily,
}) {
  final isDark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: brandBlue,
    brightness: brightness,
  );
  final baseText =
      (isDark ? ThemeData.dark() : ThemeData.light()).textTheme.apply(
            fontFamily: fontFamily,
            bodyColor: scheme.onSurface,
            displayColor: scheme.onSurface,
          );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: fontFamily,
    scaffoldBackgroundColor:
        isDark ? const Color(0xFF0D1521) : const Color(0xFFEEF2F7),
    appBarTheme: AppBarTheme(
      backgroundColor: isDark ? brandDeep : brandBlue,
      foregroundColor: Colors.white,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: fontFamily,
        color: Colors.white,
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: isDark ? const Color(0xFF16222F) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF24344A) : const Color(0xFFEAECF0),
        ),
      ),
      margin: EdgeInsets.zero,
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      selectedColor: brandBlue,
      labelStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      secondaryLabelStyle: TextStyle(
        fontFamily: fontFamily,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
      showCheckmark: false,
    ),
    textTheme: baseText.copyWith(
      headlineSmall: baseText.headlineSmall?.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        height: 1.2,
      ),
      titleLarge: baseText.titleLarge?.copyWith(
        fontSize: 19,
        fontWeight: FontWeight.w800,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        height: 1.3,
      ),
      bodyMedium: baseText.bodyMedium?.copyWith(fontSize: 14.5, height: 1.5),
      bodySmall: baseText.bodySmall?.copyWith(
        fontSize: 12.5,
        color: scheme.onSurfaceVariant,
        height: 1.45,
      ),
      labelSmall: baseText.labelSmall?.copyWith(
        fontSize: 10.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    ),
  );
}

Color severityColor(String severity) => switch (severity) {
      'critical' => const Color(0xFFB42318),
      'high' => const Color(0xFFDC6803),
      'medium' => const Color(0xFFB54708),
      _ => const Color(0xFF027A48),
    };
