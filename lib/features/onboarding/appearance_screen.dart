import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_logo.dart';

/// Matches Figma `06 · Appearance · Light` (`1:438`) & `07 · Appearance · Dark` (`1:407`).
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({
    super.key,
    required this.selectedMode,
    required this.onSelectMode,
    required this.onContinue,
    this.onBack,
  });

  final ThemeMode selectedMode;
  final ValueChanged<ThemeMode> onSelectMode;
  final VoidCallback onContinue;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final isLightSelected = selectedMode == ThemeMode.light;
    final isDarkSelected = selectedMode == ThemeMode.dark;
    final isSystem = selectedMode == ThemeMode.system;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (onBack != null)
                        ArcanaBackButton(size: 44, onPressed: onBack)
                      else
                        const SizedBox(width: 44),
                      const Spacer(),
                      const ArcanaLogoMark(size: 44),
                    ],
                  ),
                  const SizedBox(height: 36),
                  Text(
                    'Your vault.\nYour vibe.',
                    style: ArcanaTextStyles.displayHero(c.textPrimary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Choose the look that feels like you. You can change this anytime in Settings.',
                    style: ArcanaTextStyles.bodyLarge(c.textSecondary),
                  ),
                  const SizedBox(height: 32),
                  Row(
                    children: [
                      Expanded(
                        child: _ThemePreviewOption(
                          title: 'Light',
                          selected: isLightSelected,
                          colors: ArcanaColors.light,
                          onTap: () => onSelectMode(ThemeMode.light),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _ThemePreviewOption(
                          title: 'Dark',
                          selected: isDarkSelected,
                          colors: ArcanaColors.dark,
                          onTap: () => onSelectMode(ThemeMode.dark),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  InkWell(
                    onTap: () => onSelectMode(ThemeMode.system),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            isSystem
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 20,
                            color: isSystem ? c.accentText : c.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Use device settings',
                            style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  ArcanaPrimaryButton(
                    label: 'Continue  →',
                    onPressed: onContinue,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemePreviewOption extends StatelessWidget {
  const _ThemePreviewOption({
    required this.title,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String title;
  final bool selected;
  final ArcanaColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            constraints: const BoxConstraints(minHeight: 216),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.canvas,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? c.accentText : c.border,
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Arcana',
                  style: TextStyle(
                    fontFamily: ArcanaTextStyles.primaryFont,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vault health',
                        style: TextStyle(
                          fontFamily: ArcanaTextStyles.primaryFont,
                          fontSize: 10,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '92 / 100',
                        style: TextStyle(
                          fontFamily: ArcanaTextStyles.primaryFont,
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: colors.accentText,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < 3; i++) ...[
                  Container(
                    height: 12,
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: colors.border),
                    ),
                  ),
                  if (i < 2) const SizedBox(height: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(title, style: ArcanaTextStyles.bodyLarge(c.textPrimary)),
          const SizedBox(height: 4),
          Text(
            selected ? '● Selected' : '○',
            style: ArcanaTextStyles.bodySmall(
              selected ? c.accentText : c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
