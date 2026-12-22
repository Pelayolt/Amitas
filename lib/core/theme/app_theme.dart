import 'package:flutter/material.dart';

/// Semantic brand palette extension for the **«Café & Crema»** theme
/// (Light: «Crema de Mesa» · Dark: «Espresso Nocturno»), inspired directly by
/// the themed brown-and-cream A Mitas plate logo (`#4A2E23` & `#E8DED5`).
///
/// Hand-crafted without `ColorScheme.fromSeed` for guaranteed WCAG AA/AAA
/// contrast outdoors at midday and in dimly lit restaurants at 22:45.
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
    required this.accentOnDark,
    required this.onAccentOnDark,
    required this.success,
    required this.successSoft,
    required this.pending,
    required this.pendingSoft,
    required this.heroSurface,
    required this.heroOnSurface,
    required this.dockSurface,
    required this.dockOnSurface,
  });

  /// Main page background (warm oat-cream in light, dark-roast espresso in
  /// dark).
  final Color canvas;

  /// Elevated card / grouped list surface.
  final Color card;

  /// Recessed track, chip, or input fill (`#E8DED5` in light).
  final Color inset;

  /// Subtle divider / border hairline.
  final Color hairline;

  /// Primary editorial text ink (deep roasted espresso in light, warm crema in
  /// dark).
  final Color ink;

  /// Secondary / caption ink (warm mocha in light, latte taupe in dark).
  final Color inkMuted;

  /// Signature primary brand accent (roasted chestnut-espresso in light,
  /// luminous biscuit-crema in dark).
  final Color vermut;

  /// Soft tint of [vermut] for subtle badges and surfaces.
  final Color vermutSoft;

  /// Foreground text/icon color rendered on top of [vermut].
  final Color onVermut;

  /// High-contrast warm crema CTA surface rendered on dark espresso surfaces
  /// ([heroSurface] and [dockSurface]).
  final Color accentOnDark;

  /// Foreground text/icon color rendered on top of [accentOnDark].
  final Color onAccentOnDark;

  /// Balanced / settled green (harmonized sage-olive in light, sage mint in
  /// dark).
  final Color success;

  /// Soft tint of [success].
  final Color successSoft;

  /// Pending / unassigned highlight (warm honey-caramel).
  final Color pending;

  /// Soft tint of [pending].
  final Color pendingSoft;

  /// Hero capture card background (velvety deep espresso).
  final Color heroSurface;

  /// Foreground text on [heroSurface].
  final Color heroOnSurface;

  /// Floating bottom dock background (velvety deep espresso).
  final Color dockSurface;

  /// Foreground text on [dockSurface].
  final Color dockOnSurface;

  /// Light palette: «Crema de Mesa» (`#F3ECE4` / `#E8DED5` / `#4A2E23`).
  static const AmitasColors light = AmitasColors(
    canvas: Color(0xFFF3ECE4),
    card: Color(0xFFFCF9F5),
    inset: Color(0xFFE8DED5),
    hairline: Color(0xFFD9CBC0),
    ink: Color(0xFF362119),
    inkMuted: Color(0xFF765E53),
    vermut: Color(0xFF6B422E),
    vermutSoft: Color(0xFFEADFD5),
    onVermut: Color(0xFFFCF9F5),
    accentOnDark: Color(0xFFF0E4D8),
    onAccentOnDark: Color(0xFF362119),
    success: Color(0xFF2C6E4F),
    successSoft: Color(0xFFE2EFE7),
    pending: Color(0xFF9E6220),
    pendingSoft: Color(0xFFF6E9D8),
    heroSurface: Color(0xFF3E261D),
    heroOnSurface: Color(0xFFF6EFE7),
    dockSurface: Color(0xFF3E261D),
    dockOnSurface: Color(0xFFF6EFE7),
  );

  /// Dark palette: «Espresso Nocturno» (velvety dark roast & warm crema).
  static const AmitasColors dark = AmitasColors(
    canvas: Color(0xFF16110E),
    card: Color(0xFF221A16),
    inset: Color(0xFF2E241E),
    hairline: Color(0xFF40322A),
    ink: Color(0xFFF4ECE4),
    inkMuted: Color(0xFFB39E90),
    vermut: Color(0xFFD6AC86),
    vermutSoft: Color(0xFF3A2B22),
    onVermut: Color(0xFF1C120D),
    accentOnDark: Color(0xFFD6AC86),
    onAccentOnDark: Color(0xFF1C120D),
    success: Color(0xFF52C28E),
    successSoft: Color(0xFF193326),
    pending: Color(0xFFE6AE58),
    pendingSoft: Color(0xFF382816),
    heroSurface: Color(0xFF261C17),
    heroOnSurface: Color(0xFFF4ECE4),
    dockSurface: Color(0xFF2B201A),
    dockOnSurface: Color(0xFFF4ECE4),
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
    Color? accentOnDark,
    Color? onAccentOnDark,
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
      accentOnDark: accentOnDark ?? this.accentOnDark,
      onAccentOnDark: onAccentOnDark ?? this.onAccentOnDark,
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
      accentOnDark: Color.lerp(accentOnDark, other.accentOnDark, t)!,
      onAccentOnDark: Color.lerp(onAccentOnDark, other.onAccentOnDark, t)!,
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
  /// Returns the active «Café & Crema» semantic color tokens.
  AmitasColors get amitasColors =>
      Theme.of(this).extension<AmitasColors>() ?? AmitasColors.light;
}

/// Visual theme, typography helpers, and diner avatar palette for A Mitas
/// (**«Café & Crema»**).
abstract final class AppTheme {
  /// Signature roasted chestnut-espresso brand accent.
  static const Color brandSeed = Color(0xFF6B422E);

  /// Deep espresso ink color for brand headers, QR codes, and boutique cards.
  static const Color atlanticInk = Color(0xFF3E261D);

  /// Signature logo plate cream (`#EFE6DC`) from the minimalist plate icon.
  static const Color logoCream = Color(0xFFEFE6DC);

  /// Signature logo espresso (`#4A2E23`) from the themed plate icon.
  static const Color logoEspresso = Color(0xFF4A2E23);

  /// Sage-olive confirmation color when the bill reaches `0,00 €` remaining.
  static const Color balancedGreen = Color(0xFF2C6E4F);

  /// Warm honey-caramel highlight used while items remain unassigned.
  static const Color pendingAmber = Color(0xFF9E6220);

  /// Boutique warm crema paper background always used for exported PNG cards
  /// and scannable QR cards even in Dark mode.
  static const Color boutiquePaper = Color(0xFFF7F1EA);

  /// Ten curated, high-contrast warm artisanal diner colors calibrated for
  /// both Light («Crema de Mesa») and Dark («Espresso Nocturno») surfaces.
  static const List<Color> avatarPalette = [
    Color(0xFF5C3828), // Espresso
    Color(0xFF9E5B34), // Canela
    Color(0xFF2F6F54), // Salvia
    Color(0xFF35627A), // Pizarra
    Color(0xFFB57C2A), // Miel Tostada
    Color(0xFF7C485B), // Ciruela
    Color(0xFF6B7536), // Musgo
    Color(0xFFA84A3B), // Terracota
    Color(0xFF5A527A), // Lavanda Oscura
    Color(0xFF7E5C45), // Avellana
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

  /// Light «Crema de Mesa» theme.
  static ThemeData light() => _buildTheme(
        brightness: Brightness.light,
        tokens: AmitasColors.light,
        errorColor: const Color(0xFFB23A32),
        errorContainer: const Color(0xFFF6DFDD),
      );

  /// Dark «Espresso Nocturno» theme for low-light evening dining.
  static ThemeData dark() => _buildTheme(
        brightness: Brightness.dark,
        tokens: AmitasColors.dark,
        errorColor: const Color(0xFFE86C65),
        errorContainer: const Color(0xFF3F1F1D),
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
