import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/storage/vault_models.dart';
import '../../shared/widgets/arcana_buttons.dart';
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

  String _formatCheckTime(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final health = controller.computeHealth();
        final report = controller.hibpReport;
        final checking = controller.isCheckingBreaches;
        final breachErr = controller.breachError;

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
                          const SizedBox(height: 16),
                          ArcanaSecondaryButton(
                            label: checking
                                ? 'Checking prefixes…'
                                : 'Run breach check',
                            onPressed: checking
                                ? null
                                : () => controller.runBreachCheck(),
                          ),
                          if (checking) ...[
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: controller.breachProgress,
                                minHeight: 5,
                                backgroundColor: c.border,
                                color: c.accent,
                              ),
                            ),
                            if (controller.breachProgressText.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                controller.breachProgressText,
                                style:
                                    ArcanaTextStyles.caption(c.textSecondary),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ],
                          const SizedBox(height: 24),
                          Text(
                            health.attentionCount == 0
                                ? 'Everything looks strong'
                                : '${health.attentionCount} things to take care of',
                            style: ArcanaTextStyles.sectionTitle(c.textPrimary),
                          ),
                          const SizedBox(height: 14),
                          for (final breached in health.breachedItems) ...[
                            _AuditFindingCard(
                              icon: Icons.gpp_bad_outlined,
                              title: 'Compromised password',
                              subtitle:
                                  '${breached.name} · Found ${health.breachCounts[breached.id] ?? 1} time(s) in data breaches',
                              actionLabel: 'Update password  →',
                              iconColor: c.danger,
                              onTap: () => onEditLogin(breached),
                            ),
                            const SizedBox(height: 12),
                          ],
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
                          for (final stale in health.staleItems) ...[
                            _AuditFindingCard(
                              icon: Icons.schedule_outlined,
                              title: 'Stale password',
                              subtitle:
                                  '${stale.name} · Unchanged for over 180 days',
                              actionLabel: 'Update password  →',
                              iconColor: c.warning,
                              onTap: () => onEditLogin(stale),
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (breachErr != null)
                            _AuditFindingCard(
                              icon: Icons.cloud_off_outlined,
                              title: 'Breach check unavailable',
                              subtitle: breachErr,
                              actionLabel: 'Retry check  →',
                              iconColor: c.warning,
                              onTap: checking
                                  ? null
                                  : () => controller.runBreachCheck(),
                            )
                          else if (report == null)
                            _AuditFindingCard(
                              icon: Icons.verified_user_outlined,
                              title: 'HIBP k-anonymity check ready',
                              subtitle:
                                  'Only 5-character SHA-1 prefixes leave your device. Full hashes and passwords never leave Arcana.',
                              actionLabel: 'Run breach check  →',
                              iconColor: c.accentText,
                              onTap: checking
                                  ? null
                                  : () => controller.runBreachCheck(),
                            )
                          else if (health.breachedItems.isEmpty)
                            _AuditFindingCard(
                              icon: Icons.verified_user_outlined,
                              title: 'No compromised passwords',
                              subtitle:
                                  'Checked ${report.totalLoginsChecked} login(s) via k-anonymity at ${_formatCheckTime(report.checkedAt)}. Your saved logins look clear.',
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
