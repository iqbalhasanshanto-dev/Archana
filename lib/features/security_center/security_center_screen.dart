import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/storage/vault_models.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';

/// Matches Figma `23 · Arcana / Security center` (`1:680` Dark, `1:1374` Light).
class SecurityCenterScreen extends StatelessWidget {
  const SecurityCenterScreen({
    super.key,
    required this.controller,
    required this.onEditLogin,
  });

  final VaultController controller;
  final ValueChanged<LoginItem> onEditLogin;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final health = controller.computeHealth();
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: ArcanaResponsive.mobileMaxContentWidth,
                ),
                child: Column(
                  children: [
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 24),
                      child: ArcanaHeader(
                        title: 'Security center',
                        subtitle: 'A healthier vault starts here.',
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                        children: [
                          VaultHealthCard(
                            score: health.score,
                            strongCount: health.strongCount,
                            attentionCount: health.attentionCount,
                          ),
                          const SizedBox(height: 24),
                          Text(
                            health.attentionCount == 0
                                ? 'Everything looks strong'
                                : '${health.attentionCount} things to take care of',
                            style: ArcanaTextStyles.sectionTitle(c.textPrimary),
                          ),
                          const SizedBox(height: 14),
                          for (final weak in health.weakItems) ...[
                            _AuditFindingCard(
                              icon: Icons.vpn_key_outlined,
                              title: 'Weak password',
                              subtitle:
                                  '${weak.name} · Shorter than 12 characters or low entropy',
                              actionLabel: 'Update password  →',
                              iconColor: c.textSecondary,
                              onTap: () => onEditLogin(weak),
                            ),
                            const SizedBox(height: 12),
                          ],
                          for (final group in health.reusedGroups) ...[
                            _AuditFindingCard(
                              icon: Icons.vpn_key_outlined,
                              title: 'Reused password',
                              subtitle:
                                  '${group.first.name} · Also used on ${group.length - 1} other login(s)',
                              actionLabel: 'Update password  →',
                              iconColor: c.textSecondary,
                              onTap: () => onEditLogin(group.first),
                            ),
                            const SizedBox(height: 12),
                          ],
                          _AuditFindingCard(
                            icon: Icons.verified_user_outlined,
                            title: 'Breach check (HIBP k-anonymity)',
                            subtitle:
                                'Live SHA-1 prefix breach checks activate in Phase 5.',
                            iconColor: c.accentText,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AuditFindingCard extends StatelessWidget {
  const _AuditFindingCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.iconColor,
    this.actionLabel,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color iconColor;
  final String? actionLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ArcanaRadii.card),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 22, color: iconColor),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: ArcanaTextStyles.bodyLarge(c.textPrimary)),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: ArcanaTextStyles.bodySmall(c.textSecondary),
                ),
                if (actionLabel != null && onTap != null) ...[
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: onTap,
                    child: Text(
                      actionLabel!,
                      style: ArcanaTextStyles.bodySmall(c.accentText),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
