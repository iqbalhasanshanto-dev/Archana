import 'package:flutter/material.dart';

/// Spacing constants matching the Figma `412×917` design grid.
abstract final class ArcanaSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double base = 16;
  static const double lg = 20;
  static const double screen = 24;
  static const double xl = 32;

  static const double ctaHeight = 54;
  static const double secondaryCtaHeight = 50;
  static const double inputHeight = 52;
  static const double searchHeight = 48;
  static const double notesMinHeight = 112;
  static const double headerHeight = 96;
  static const double pillNavWidth = 292;
  static const double pillNavHeight = 72;
  static const double fabSize = 52;
}

/// Border radii matching Figma measurements.
abstract final class ArcanaRadii {
  static const double xs = 3;
  static const double iconTile = 10;
  static const double chip = 18;
  static const double input = 16;
  static const double card = 24;
  static const double pill = 27;
  static const double sheet = 28;
  static const double deviceFrame = 32;
}

/// Typography styles locked to `Outfit` (primary/display) and `Inter` (CTAs).
abstract final class ArcanaTextStyles {
  static const String primaryFont = 'Outfit';
  static const String ctaFont = 'Inter';

  static TextStyle splashTitle(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 54,
        fontWeight: FontWeight.w500,
        height: 1.25,
        color: color,
      );

  static TextStyle displayHero(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 43,
        fontWeight: FontWeight.w300,
        height: 1.2,
        color: color,
      );

  static TextStyle pageTitle(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 28,
        fontWeight: FontWeight.w400,
        height: 1.25,
        color: color,
      );

  static TextStyle headerTitle(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 25,
        fontWeight: FontWeight.w400,
        height: 1.3,
        color: color,
      );

  static TextStyle sectionTitle(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 20,
        fontWeight: FontWeight.w400,
        height: 1.25,
        color: color,
      );

  static TextStyle healthScore(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 52,
        fontWeight: FontWeight.w400,
        height: 1.05,
        color: color,
      );

  static TextStyle bodyLarge(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 17,
        fontWeight: FontWeight.w400,
        height: 1.25,
        color: color,
      );

  static TextStyle bodyMedium(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.3,
        color: color,
      );

  static TextStyle bodySmall(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.3,
        color: color,
      );

  static TextStyle caption(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.3,
        color: color,
      );

  static TextStyle eyebrow(Color color) => TextStyle(
        fontFamily: primaryFont,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.9,
        height: 1.25,
        color: color,
      );

  static TextStyle ctaLabel(Color color) => TextStyle(
        fontFamily: ctaFont,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: color,
      );

  static TextStyle compactAction(Color color) => TextStyle(
        fontFamily: ctaFont,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: color,
      );
}

/// Verified Dark & Light color tokens extracted from Figma file `xHcBT05jO9s23ogY8LA4pQ`.
@immutable
final class ArcanaColors extends ThemeExtension<ArcanaColors> {
  const ArcanaColors({
    required this.canvas,
    required this.splashCanvas,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceMuted,
    required this.iconTileBg,
    required this.border,
    required this.borderStrong,
    required this.progressTrack,
    required this.accent,
    required this.accentSplash,
    required this.accentText,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.warning,
    required this.success,
    required this.danger,
    required this.splashGrid,
    required this.navPillBg,
    required this.scrim,
    required this.emerald,
    required this.sky,
    required this.amber,
    required this.coral,
  });

  /// Exact Dark Theme tokens from Figma (`01`, `02`, `34` + Dark frames).
  static const ArcanaColors dark = ArcanaColors(
    canvas: Color(0xFF000000),
    splashCanvas: Color(0xFF101110),
    surface: Color(0xFF161616),
    surfaceElevated: Color(0xFF202020),
    surfaceMuted: Color(0xFF151515),
    iconTileBg: Color(0xFF303522),
    border: Color(0xFF333333),
    borderStrong: Color(0xFF383838),
    progressTrack: Color(0xFF33372F),
    accent: Color(0xFFC6FF3A),
    accentSplash: Color(0xFFBAFF3C),
    accentText: Color(0xFFC6FF3A),
    onAccent: Color(0xFF141414),
    textPrimary: Color(0xFFF5F5F2),
    textSecondary: Color(0xFFA3A3A3),
    textMuted: Color(0xFF777777),
    warning: Color(0xFFF5B041),
    success: Color(0xFFC6FF3A),
    danger: Color(0xFFFF6B6B),
    splashGrid: Color(0xFF22261D),
    navPillBg: Color(0xFF161616),
    scrim: Color(0xCC000000),
    emerald: Color(0xFF4ADE80),
    sky: Color(0xFF38BDF8),
    amber: Color(0xFFF5B041),
    coral: Color(0xFFFB7185),
  );

  /// Exact Light Theme tokens sampled from Figma Light screenshots (`09`, `20`, `23`, `28`).
  static const ArcanaColors light = ArcanaColors(
    canvas: Color(0xFFF7F8F4),
    splashCanvas: Color(0xFFF7F8F4),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF0F2EA),
    iconTileBg: Color(0xFFF0F2EA),
    border: Color(0xFFDDE0D7),
    borderStrong: Color(0xFFCFCFC7),
    progressTrack: Color(0xFFDBDDD4),
    accent: Color(0xFFC7FF39),
    accentSplash: Color(0xFFC4FF33),
    accentText: Color(0xFF496A08),
    onAccent: Color(0xFF181A13),
    textPrimary: Color(0xFF181A13),
    textSecondary: Color(0xFF60655B),
    textMuted: Color(0xFF8C9086),
    warning: Color(0xFF905714),
    success: Color(0xFF496A08),
    danger: Color(0xFFC62828),
    splashGrid: Color(0xFFE5E7DF),
    navPillBg: Color(0xFFFFFFFF),
    scrim: Color(0x80181A13),
    emerald: Color(0xFF15803D),
    sky: Color(0xFF0369A1),
    amber: Color(0xFF905714),
    coral: Color(0xFFBE123C),
  );

  final Color canvas;
  final Color splashCanvas;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceMuted;
  final Color iconTileBg;
  final Color border;
  final Color borderStrong;
  final Color progressTrack;
  final Color accent;
  final Color accentSplash;
  final Color accentText;
  final Color onAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color warning;
  final Color success;
  final Color danger;
  final Color splashGrid;
  final Color navPillBg;
  final Color scrim;
  final Color emerald;
  final Color sky;
  final Color amber;
  final Color coral;

  /// Subtle translucent background tint for semantic icon tiles and pills.
  Color tintOf(Color accentColor) =>
      accentColor.withValues(alpha: canvas.computeLuminance() > 0.5 ? 0.12 : 0.16);

  @override
  ArcanaColors copyWith({
    Color? canvas,
    Color? splashCanvas,
    Color? surface,
    Color? surfaceElevated,
    Color? surfaceMuted,
    Color? iconTileBg,
    Color? border,
    Color? borderStrong,
    Color? progressTrack,
    Color? accent,
    Color? accentSplash,
    Color? accentText,
    Color? onAccent,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? warning,
    Color? success,
    Color? danger,
    Color? splashGrid,
    Color? navPillBg,
    Color? scrim,
    Color? emerald,
    Color? sky,
    Color? amber,
    Color? coral,
  }) {
    return ArcanaColors(
      canvas: canvas ?? this.canvas,
      splashCanvas: splashCanvas ?? this.splashCanvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      iconTileBg: iconTileBg ?? this.iconTileBg,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      progressTrack: progressTrack ?? this.progressTrack,
      accent: accent ?? this.accent,
      accentSplash: accentSplash ?? this.accentSplash,
      accentText: accentText ?? this.accentText,
      onAccent: onAccent ?? this.onAccent,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      warning: warning ?? this.warning,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      splashGrid: splashGrid ?? this.splashGrid,
      navPillBg: navPillBg ?? this.navPillBg,
      scrim: scrim ?? this.scrim,
      emerald: emerald ?? this.emerald,
      sky: sky ?? this.sky,
      amber: amber ?? this.amber,
      coral: coral ?? this.coral,
    );
  }

  @override
  ArcanaColors lerp(covariant ThemeExtension<ArcanaColors>? other, double t) {
    if (other is! ArcanaColors) return this;
    return ArcanaColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      splashCanvas: Color.lerp(splashCanvas, other.splashCanvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      surfaceMuted: Color.lerp(surfaceMuted, other.surfaceMuted, t)!,
      iconTileBg: Color.lerp(iconTileBg, other.iconTileBg, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      progressTrack: Color.lerp(progressTrack, other.progressTrack, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSplash: Color.lerp(accentSplash, other.accentSplash, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      splashGrid: Color.lerp(splashGrid, other.splashGrid, t)!,
      navPillBg: Color.lerp(navPillBg, other.navPillBg, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      emerald: Color.lerp(emerald, other.emerald, t)!,
      sky: Color.lerp(sky, other.sky, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      coral: Color.lerp(coral, other.coral, t)!,
    );
  }
}

extension ArcanaThemeContextX on BuildContext {
  ArcanaColors get arcana =>
      Theme.of(this).extension<ArcanaColors>() ?? ArcanaColors.dark;
}
