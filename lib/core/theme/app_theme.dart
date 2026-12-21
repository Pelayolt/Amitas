import 'package:flutter/material.dart';

/// Semantic brand palette extension for the **«Sobremesa Atlántica»** theme
/// (Light: «Papel de Mesa» · Dark: «Bistró Nocturno»).
///
/// Hand-crafted without `ColorScheme.fromSeed` so A Mitas has its own iconic
/// Mediterranean/Atlantic hospitality identity with guaranteed WCAG AA contrast
/// both outdoors at midday and in dimly lit restaurants at 22:45.
@immutable
final class AmitasColors extends ThemeExtension<AmitasColors> {
  /// Creates an [AmitasColors] token bundle.
  const AmitasColors({
    required this.canvas,
    required this.card,
    required this.inset,
    required this.hairline,
    required this.ink,
    required this.inkMuted,
    required this.vermut,
    required this.vermutSoft,
    required this.onVermut,
    required this.success,
    required this.successSoft,
    required this.pending,
    required this.pendingSoft,
    required this.heroSurface,
    required this.heroOnSurface,
    required this.dockSurface,
    required this.dockOnSurface,
  });

  /// Main page background (warm cotton paper in light, warm obsidian in dark).
  final Color canvas;

  /// Elevated card / grouped list surface.
  final Color card;

  /// Recessed track, chip, or input fill.
  final Color inset;

  /// Subtle divider / border hairline.
  final Color hairline;

  /// Primary editorial text ink.
  final Color ink;

  /// Secondary / caption ink.
  final Color inkMuted;

  /// Signature Vermut brand accent.
  final Color vermut;

  /// Soft tint of Vermut for subtle badges and surfaces.
  final Color vermutSoft;

  /// Foreground text/icon color rendered on top of [vermut].
  final Color onVermut;

  /// Balanced / settled green (Olive in light, Atlantic Mint in dark).
  final Color success;

  /// Soft tint of [success].
  final Color successSoft;

  /// Pending / unassigned highlight (Warm Amber).
  final Color pending;

  /// Soft tint of [pending].
  final Color pendingSoft;

  /// Hero capture card background.
  final Color heroSurface;

  /// Foreground text on [heroSurface].
  final Color heroOnSurface;

  /// Floating bottom dock background.
  final Color dockSurface;

  /// Foreground text on [dockSurface].
  final Color dockOnSurface;

  /// Light palette: «Papel de Mesa».
  static const AmitasColors light = AmitasColors(
    canvas: Color(0xFFF6F1E7),
    card: Color(0xFFFFFDF9),
    inset: Color(0xFFECE5D8),
    hairline: Color(0xFFE2D9C8),
    ink: Color(0xFF112233),
    inkMuted: Color(0xFF556270),
    vermut: Color(0xFFCF4221),
    vermutSoft: Color(0xFFFCEAE5),
    onVermut: Color(0xFFFFFDF9),
    success: Color(0xFF1E7A56),
    successSoft: Color(0xFFE2F4EC),
    pending: Color(0xFFB86B14),
    pendingSoft: Color(0xFFFCF0DD),
    heroSurface: Color(0xFF112233),
    heroOnSurface: Color(0xFFFFFDF9),
    dockSurface: Color(0xFF112233),
    dockOnSurface: Color(0xFFFFFDF9),
  );

  /// Dark palette: «Bistró Nocturno» (22:45 dinner-table comfort).
  static const AmitasColors dark = AmitasColors(
    canvas: Color(0xFF121110),
    card: Color(0xFF1C1A18),
    inset: Color(0xFF262320),
    hairline: Color(0xFF322E29),
    ink: Color(0xFFF5F0E6),
    inkMuted: Color(0xFF9E968B),
    vermut: Color(0xFFF2643D),
    vermutSoft: Color(0xFF3A1F18),
    onVermut: Color(0xFF121110),
    success: Color(0xFF34D399),
    successSoft: Color(0xFF133328),
    pending: Color(0xFFF5B041),
    pendingSoft: Color(0xFF362814),
    heroSurface: Color(0xFF1C1A18),
    heroOnSurface: Color(0xFFF5F0E6),
    dockSurface: Color(0xFF262320),
    dockOnSurface: Color(0xFFF5F0E6),
  );

  @override
  AmitasColors copyWith({
    Color? canvas,
    Color? card,
    Color? inset,
    Color? hairline,
    Color? ink,
    Color? inkMuted,
    Color? vermut,
    Color? vermutSoft,
    Color? onVermut,
    Color? success,
    Color? successSoft,
    Color? pending,
    Color? pendingSoft,
    Color? heroSurface,
    Color? heroOnSurface,
    Color? dockSurface,
    Color? dockOnSurface,
  }) {
    return AmitasColors(
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      inset: inset ?? this.inset,
      hairline: hairline ?? this.hairline,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      vermut: vermut ?? this.vermut,
      vermutSoft: vermutSoft ?? this.vermutSoft,
      onVermut: onVermut ?? this.onVermut,
      success: success ?? this.success,
      successSoft: successSoft ?? this.successSoft,
      pending: pending ?? this.pending,
      pendingSoft: pendingSoft ?? this.pendingSoft,
      heroSurface: heroSurface ?? this.heroSurface,
      heroOnSurface: heroOnSurface ?? this.heroOnSurface,
      dockSurface: dockSurface ?? this.dockSurface,
      dockOnSurface: dockOnSurface ?? this.dockOnSurface,
    );
  }

  @override
  AmitasColors lerp(covariant ThemeExtension<AmitasColors>? other, double t) {
    if (other is! AmitasColors) return this;
    return AmitasColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      inset: Color.lerp(inset, other.inset, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      vermut: Color.lerp(vermut, other.vermut, t)!,
      vermutSoft: Color.lerp(vermutSoft, other.vermutSoft, t)!,
      onVermut: Color.lerp(onVermut, other.onVermut, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      pending: Color.lerp(pending, other.pending, t)!,
      pendingSoft: Color.lerp(pendingSoft, other.pendingSoft, t)!,
      heroSurface: Color.lerp(heroSurface, other.heroSurface, t)!,
      heroOnSurface: Color.lerp(heroOnSurface, other.heroOnSurface, t)!,
      dockSurface: Color.lerp(dockSurface, other.dockSurface, t)!,
      dockOnSurface: Color.lerp(dockOnSurface, other.dockOnSurface, t)!,
    );
  }
}

/// Convenience accessor for [AmitasColors] on any [BuildContext].
extension AmitasColorsContext on BuildContext {
  /// Returns the active «Sobremesa Atlántica» semantic color tokens.
  AmitasColors get amitasColors =>
      Theme.of(this).extension<AmitasColors>() ?? AmitasColors.light;
}

/// Visual theme, typography helpers, and diner avatar palette for A Mitas
/// (**«Sobremesa Atlántica»**).
abstract final class AppTheme {
  /// Signature Vermut brand accent.
  static const Color brandSeed = Color(0xFFCF4221);

  /// Atlantic deep ink color for brand headers and boutique receipt cards.
  static const Color atlanticInk = Color(0xFF112233);

  /// Olive confirmation color when the bill reaches `0,00 €` remaining.
  static const Color balancedGreen = Color(0xFF1E7A56);

  /// Warm amber highlight used while items remain unassigned.
  static const Color pendingAmber = Color(0xFFB86B14);

  /// Boutique warm paper background always used for exported PNG cards and
  /// scannable QR cards even in Dark mode.
  static const Color boutiquePaper = Color(0xFFFAF6EE);

  /// Ten high-contrast, color-blind-friendly diner avatar colors calibrated for
  /// both Light («Papel de Mesa») and Dark («Bistró Nocturno») surfaces.
  static const List<Color> avatarPalette = [
    Color(0xFFCF4221), // Vermut
    Color(0xFF1F6E8C), // Ría Atlántica
    Color(0xFF1E7A56), // Oliva
    Color(0xFFC7821A), // Orujo
    Color(0xFF7B4B94), // Mencía
    Color(0xFFC43E6B), // Frambuesa
    Color(0xFF3563C2), // Añil
    Color(0xFF0D8A8A), // Espuma
    Color(0xFF6E8B2B), // Toxo
    Color(0xFF8C5A3C), // Café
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

  /// Light «Papel de Mesa» theme.
  static ThemeData light() => _buildTheme(
        brightness: Brightness.light,
        tokens: AmitasColors.light,
        errorColor: const Color(0xFFC23030),
        errorContainer: const Color(0xFFFCE4E4),
      );

  /// Dark «Bistró Nocturno» theme for low-light evening dining.
  static ThemeData dark() => _buildTheme(
        brightness: Brightness.dark,
        tokens: AmitasColors.dark,
        errorColor: const Color(0xFFFF6B73),
        errorContainer: const Color(0xFF3D1A1D),
      );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required AmitasColors tokens,
    required Color errorColor,
    required Color errorContainer,
  }) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: tokens.vermut,
      onPrimary: tokens.onVermut,
      primaryContainer: tokens.vermutSoft,
      onPrimaryContainer: tokens.vermut,
      secondary: tokens.success,
      onSecondary: isDark ? const Color(0xFF0B1F16) : Colors.white,
      secondaryContainer: tokens.inset,
      onSecondaryContainer: tokens.ink,
      tertiary: tokens.pending,
      onTertiary: isDark ? const Color(0xFF1F1406) : Colors.white,
      error: errorColor,
      onError: isDark ? const Color(0xFF2B0B0D) : Colors.white,
      errorContainer: errorContainer,
      onErrorContainer: errorColor,
      surface: tokens.canvas,
      onSurface: tokens.ink,
      surfaceContainerLowest: tokens.card,
      surfaceContainerLow: tokens.card,
      surfaceContainer: tokens.inset,
      surfaceContainerHigh: tokens.inset,
      surfaceContainerHighest: tokens.inset,
      onSurfaceVariant: tokens.inkMuted,
      outline: tokens.hairline,
      outlineVariant: tokens.hairline,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: tokens.dockSurface,
      onInverseSurface: tokens.dockOnSurface,
      inversePrimary: tokens.vermut,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.canvas,
      extensions: [tokens],
      dividerTheme: DividerThemeData(
        color: tokens.hairline,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: tokens.canvas,
        foregroundColor: tokens.ink,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: tokens.ink,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: tokens.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: tokens.hairline),
        ),
        margin: EdgeInsets.zero,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: tokens.card,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: tokens.inkMuted.withAlpha(110),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        titleTextStyle: TextStyle(
          color: tokens.ink,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: tokens.vermut,
          foregroundColor: tokens.onVermut,
          minimumSize: const Size(48, 50),
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: tokens.ink,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: tokens.hairline, width: 1.2),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tokens.vermut,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.inset,
        labelStyle: TextStyle(color: tokens.inkMuted),
        hintStyle: TextStyle(color: tokens.inkMuted.withAlpha(180)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: tokens.vermut, width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: tokens.vermut,
        inactiveTrackColor: tokens.inset,
        thumbColor: tokens.vermut,
        overlayColor: tokens.vermut.withAlpha(32),
        trackHeight: 5,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: tokens.dockSurface,
        contentTextStyle: TextStyle(
          color: tokens.dockOnSurface,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: tokens.inset,
        selectedColor: tokens.vermutSoft,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: TextStyle(
          color: tokens.ink,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );
  }
}
