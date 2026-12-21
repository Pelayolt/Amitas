import 'package:flutter/material.dart';

/// Material 3 visual theme, typography helpers, and accessible diner avatar
/// palette for A Mitas.
abstract final class AppTheme {
  /// Warm Mediterranean terracotta seed color for the Material 3 palette.
  static const Color brandSeed = Color(0xFFD95D39);

  /// Emerald confirmation color used when the bill reaches `0,00 €` remaining.
  static const Color balancedGreen = Color(0xFF1B8A5A);

  /// Warm amber highlight used while items remain unassigned.
  static const Color pendingAmber = Color(0xFFC86D00);

  /// Ten high-contrast, color-blind-friendly avatar colors for table diners.
  static const List<Color> avatarPalette = [
    Color(0xFFD95D39), // Terracotta
    Color(0xFF2B6CB0), // Atlantic Blue
    Color(0xFF2F855A), // Galician Moss
    Color(0xFF805AD5), // Grape
    Color(0xFFD69E2E), // Saffron
    Color(0xFFC53030), // Rioja Crimson
    Color(0xFF00838F), // Deep Teal
    Color(0xFFB83280), // Berry
    Color(0xFF4A5568), // Slate
    Color(0xFF6B46C1), // Indigo
  ];

  /// Returns a deterministic avatar color for [colorIndex].
  static Color avatarColorFor(int colorIndex) {
    final safeIndex = colorIndex.abs() % avatarPalette.length;
    return avatarPalette[safeIndex];
  }

  /// Numeric text style using tabular figures so aligned prices never jitter.
  static TextStyle tabularPriceStyle(
    TextStyle? base, {
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
  }) {
    return (base ?? const TextStyle()).copyWith(
      fontWeight: fontWeight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Light Material 3 theme optimized for dim and bright restaurant tables.
  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: brandSeed,
      surface: const Color(0xFFFAF7F4),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFFAF7F4),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        titleTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colorScheme.outlineVariant.withAlpha(140)),
        ),
        margin: EdgeInsets.zero,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withAlpha(110),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
