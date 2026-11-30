import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';

/// Primary electric-lime pill CTA (`54px` default, `Inter` SemiBold `16px`).
class ArcanaPrimaryButton extends StatelessWidget {
  const ArcanaPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = ArcanaSpacing.ctaHeight,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final enabled = onPressed != null && !isLoading;

    return SizedBox(
      width: double.infinity,
      height: height,
      child: FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          disabledBackgroundColor: c.accent.withValues(alpha: 0.45),
          foregroundColor: c.onAccent,
          disabledForegroundColor: c.onAccent.withValues(alpha: 0.65),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(height / 2),
          ),
        ),
        child: isLoading
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: c.onAccent,
                ),
              )
            : Text(
                label,
                textAlign: TextAlign.center,
                style: ArcanaTextStyles.ctaLabel(c.onAccent),
              ),
      ),
    );
  }
}

/// Secondary outlined pill button (`50px` default).
class ArcanaSecondaryButton extends StatelessWidget {
  const ArcanaSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = ArcanaSpacing.secondaryCtaHeight,
    this.textColor,
    this.textStyle,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final Color? textColor;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final fg = textColor ?? c.textPrimary;

    return SizedBox(
      width: double.infinity,
      height: height,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          backgroundColor: c.surface,
          foregroundColor: fg,
          side: BorderSide(color: c.border),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(height / 2),
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: textStyle ?? ArcanaTextStyles.ctaLabel(fg),
        ),
      ),
    );
  }
}

/// Circular back button matching Figma `Back` (`40×40` or `44×44`).
class ArcanaBackButton extends StatelessWidget {
  const ArcanaBackButton({
    super.key,
    this.onPressed,
    this.size = 40,
  });

  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Material(
      color: c.surfaceMuted,
      shape: CircleBorder(
        side: BorderSide(color: c.border, width: 1),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed ?? () => Navigator.of(context).maybePop(),
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(
            Icons.chevron_left_rounded,
            color: c.textPrimary,
            size: size * 0.6,
          ),
        ),
      ),
    );
  }
}
