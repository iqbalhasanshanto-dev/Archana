import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../shared/widgets/arcana_header.dart';

/// Matches Figma `10 · Arcana / Notifications` (`1:133` Dark, `1:1067` Light).
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({
    super.key,
    required this.controller,
    required this.onOpenSecurityCenter,
    required this.onOpenSettings,
  });

  final VaultController controller;
  final VoidCallback onOpenSecurityCenter;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.notifications;
        final unread = controller.unreadNotificationCount;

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
                        title: 'Notifications',
                        subtitle: 'Stay on top of your vault.',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        children: [
                          Text(
                            '$unread unread',
                            style: ArcanaTextStyles.bodySmall(c.textSecondary),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: unread > 0
                                ? controller.markAllNotificationsRead
                                : null,
                            child: Text(
                              'Mark all as read',
                              style: ArcanaTextStyles.bodySmall(c.accentText),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                        children: [
                          const ArcanaSectionEyebrow('TODAY'),
                          const SizedBox(height: 12),
                          for (final n in items) ...[
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: BoxDecoration(
                                color: c.surface,
                                borderRadius:
                                    BorderRadius.circular(ArcanaRadii.card),
                                border: Border.all(
                                  color: n.isUnread ? c.accentText : c.border,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        n.icon,
                                        size: 20,
                                        color: c.accentText,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          n.title,
                                          style: ArcanaTextStyles.bodyLarge(
                                            c.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    n.subtitle,
                                    style: ArcanaTextStyles.bodySmall(
                                      c.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    n.body,
                                    style: ArcanaTextStyles.caption(
                                      c.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Row(
                                    children: [
                                      Text(
                                        n.timestampLabel,
                                        style: ArcanaTextStyles.caption(
                                          c.textMuted,
                                        ),
                                      ),
                                      const Spacer(),
                                      InkWell(
                                        onTap: () {
                                          if (n.id == 'notif-sync') {
                                            onOpenSettings();
                                          } else {
                                            onOpenSecurityCenter();
                                          }
                                        },
                                        child: Text(
                                          '${n.actionLabel}  →',
                                          style: ArcanaTextStyles.bodySmall(
                                            c.accentText,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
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
