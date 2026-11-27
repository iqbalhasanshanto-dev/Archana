import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_logo.dart';

/// Matches Figma `02 · Arcana / Onboarding` (`1:541` Dark, `1:813` Light).
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({
    super.key,
    required this.onGetStarted,
    required this.onSignIn,
  });

  final VoidCallback onGetStarted;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      ArcanaLogoMark(size: 44),
                    ],
                  ),
                  const SizedBox(height: 44),
                  Center(
                    child: Container(
                      width: 300,
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(ArcanaRadii.card),
                        border: Border.all(color: c.border),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _PreviewHeader(),
                          SizedBox(height: 20),
                          _VaultPreviewRow(
                            icon: Icons.north_east_rounded,
                            title: 'Saved logins',
                            subtitle: '••••••••••••••••',
                          ),
                          SizedBox(height: 16),
                          _VaultPreviewRow(
                            icon: Icons.credit_card_outlined,
                            title: 'Payment cards',
                            subtitle: 'Visa  ••••  4242',
                          ),
                          SizedBox(height: 16),
                          _VaultPreviewRow(
                            icon: Icons.notes_rounded,
                            title: 'Secure notes',
                            subtitle: 'Only you hold the key',
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 44),
                  Text(
                    'One safe place.\nFor everything.',
                    style: ArcanaTextStyles.displayHero(c.textPrimary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Passwords, cards, and private notes. Keep them together. Keep them yours.',
                    style: ArcanaTextStyles.bodyLarge(c.textSecondary),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Container(
                        width: 26,
                        height: 5,
                        decoration: BoxDecoration(
                          color: c.accent,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Container(
                        width: 6,
                        height: 5,
                        decoration: BoxDecoration(
                          color: c.progressTrack,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Container(
                        width: 6,
                        height: 5,
                        decoration: BoxDecoration(
                          color: c.progressTrack,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  ArcanaPrimaryButton(
                    label: 'Get started  →',
                    onPressed: onGetStarted,
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: TextButton(
                      onPressed: onSignIn,
                      child: Text(
                        'Already have a vault? Sign in',
                        style: ArcanaTextStyles.bodySmall(c.textSecondary),
                      ),
                    ),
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

class _PreviewHeader extends StatelessWidget {
  const _PreviewHeader();

  @override
  Widget build(BuildContext context) {
    return Text(
      'YOUR PERSONAL VAULT',
      style: ArcanaTextStyles.eyebrow(context.arcana.accentText),
    );
  }
}

class _VaultPreviewRow extends StatelessWidget {
  const _VaultPreviewRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: c.iconTileBg,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 18, color: c.accentText),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: ArcanaTextStyles.bodyMedium(c.textPrimary)),
              Text(subtitle, style: ArcanaTextStyles.caption(c.textSecondary)),
            ],
          ),
        ),
      ],
    );
  }
}
