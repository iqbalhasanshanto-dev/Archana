import 'package:flutter/material.dart';

import 'arcana_tokens.dart';

/// Builds Dark & Light [ThemeData] strictly from [ArcanaColors] and bundled
/// `Outfit` + `Inter` fonts.
abstract final class ArcanaTheme {
  static ThemeData dark() => _build(ArcanaColors.dark, Brightness.dark);

  static ThemeData light() => _build(ArcanaColors.light, Brightness.light);

  static ThemeData _build(ArcanaColors c, Brightness brightness) {
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: ArcanaTextStyles.primaryFont,
      scaffoldBackgroundColor: c.canvas,
      canvasColor: c.canvas,
      dividerColor: c.border,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: c.accent,
        onPrimary: c.onAccent,
        secondary: c.accentText,
        onSecondary: c.onAccent,
        error: c.danger,
        onError: Colors.white,
        surface: c.surface,
        onSurface: c.textPrimary,
      ),
      extensions: <ThemeExtension<dynamic>>[c],
    );

    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: c.canvas,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceElevated,
        contentTextStyle: ArcanaTextStyles.bodySmall(c.textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ArcanaRadii.input),
          side: BorderSide(color: c.border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ArcanaRadii.card),
          side: BorderSide(color: c.border),
        ),
      ),
    );
  }
}
