import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/vault_controller.dart';
import '../../core/storage/vault_models.dart';
import '../../shared/widgets/arcana_cards.dart';

/// Matches Figma `09 · Arcana / Overview` (`1:190` Dark, `1:975` Light).
class OverviewScreen extends StatelessWidget {
  const OverviewScreen({
    super.key,
    required this.controller,
    required this.onOpenNotifications,
    required this.onOpenSettings,
    required this.onOpenSecurityCenter,
    required this.onOpenVaultWithFilter,
    required this.onOpenItem,
  });

  final VaultController controller;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenSecurityCenter;
  final ValueChanged<VaultItemType?> onOpenVaultWithFilter;
  final ValueChanged<VaultItem> onOpenItem;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final items = controller.items;
    final health = controller.computeHealth();

    final loginCount = items.whereType<LoginItem>().length;
    final cardCount = items.whereType<CardItem>().length;
    final identityCount = items.whereType<IdentityItem>().length;
    final noteCount = items.whereType<SecureNoteItem>().length;
    final recent = items.take(3).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 120),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _greetingForHour(DateTime.now().hour),
                    style: ArcanaTextStyles.bodySmall(c.textSecondary),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    controller.userFullName,
                    style: ArcanaTextStyles.pageTitle(c.textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            _CircleHeaderButton(
              icon: Icons.notifications_none_rounded,
              showDot: controller.unreadNotificationCount > 0,
              onTap: onOpenNotifications,
            ),
            const SizedBox(width: 10),
            _CircleHeaderButton(
              icon: Icons.person_outline_rounded,
              onTap: onOpenSettings,
            ),
          ],
        ),
        const SizedBox(height: 24),
        VaultHealthCard(
          score: health.score,
          strongCount: health.strongCount,
          attentionCount: health.attentionCount,
          onTapAttention: onOpenSecurityCenter,
        ),
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(
              child: Text(
                'Your vault',
                style: ArcanaTextStyles.sectionTitle(c.textPrimary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${items.length} items',
              style: ArcanaTextStyles.bodySmall(c.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: VaultCategoryTile(
                icon: Icons.vpn_key_outlined,
                label: 'Logins',
                count: loginCount,
                accentColor: c.emerald,
                onTap: () => onOpenVaultWithFilter(VaultItemType.login),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: VaultCategoryTile(
                icon: Icons.credit_card_outlined,
                label: 'Cards',
                count: cardCount,
                accentColor: c.sky,
                onTap: () => onOpenVaultWithFilter(VaultItemType.card),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: VaultCategoryTile(
                icon: Icons.badge_outlined,
                label: 'Identities',
                count: identityCount,
                accentColor: c.amber,
                onTap: () => onOpenVaultWithFilter(VaultItemType.identity),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: VaultCategoryTile(
                icon: Icons.notes_rounded,
                label: 'Notes',
                count: noteCount,
                accentColor: c.coral,
                onTap: () => onOpenVaultWithFilter(VaultItemType.secureNote),
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(
              child: Text(
                'Recently used',
                style: ArcanaTextStyles.sectionTitle(c.textPrimary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => onOpenVaultWithFilter(null),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  'View all →',
                  style: ArcanaTextStyles.bodySmall(c.accentText),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (recent.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.border),
            ),
            child: Text(
              'Your vault is empty. Tap + to add your first login, card, identity, or secure note.',
              style: ArcanaTextStyles.bodySmall(c.textSecondary),
            ),
          )
        else
          for (final item in recent) ...[
            Builder(
              builder: (context) {
                final accent = colorForVaultItem(item.itemType, c);
                return VaultItemRow(
                  icon: iconForVaultItem(item.itemType),
                  title: item.name,
                  subtitle: subtitleForVaultItem(item),
                  iconColor: accent,
                  iconBgColor: c.tintOf(accent),
                  onTap: () => onOpenItem(item),
                );
              },
            ),
            const SizedBox(height: 10),
          ],
        const SizedBox(height: 12),
        Row(
          children: [
            Icon(
              switch (controller.syncState) {
                VaultSyncState.syncing => Icons.sync_rounded,
                VaultSyncState.offline => Icons.cloud_off_outlined,
                VaultSyncState.error => Icons.error_outline_rounded,
                VaultSyncState.synced || VaultSyncState.idle =>
                  Icons.check_rounded,
              },
              size: 15,
              color: controller.syncState == VaultSyncState.error
                  ? c.warning
                  : c.textSecondary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                controller.syncStatusLabel,
                style: ArcanaTextStyles.caption(c.textSecondary),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static String _greetingForHour(int hour) {
    if (hour < 12) return 'Good morning,';
    if (hour < 17) return 'Good afternoon,';
    return 'Good evening,';
  }
}

class _CircleHeaderButton extends StatelessWidget {
  const _CircleHeaderButton({
    required this.icon,
    required this.onTap,
    this.showDot = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool showDot;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: c.surfaceElevated,
          shape: CircleBorder(side: BorderSide(color: c.border)),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(icon, size: 21, color: c.textPrimary),
            ),
          ),
        ),
        if (showDot)
          Positioned(
            right: 2,
            top: 2,
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: c.accent,
                shape: BoxShape.circle,
              ),
            ),
          ),
      ],
    );
  }
}

IconData iconForVaultItem(VaultItemType type) => switch (type) {
      VaultItemType.login => Icons.vpn_key_outlined,
      VaultItemType.card => Icons.credit_card_outlined,
      VaultItemType.identity => Icons.badge_outlined,
      VaultItemType.secureNote => Icons.notes_rounded,
    };

Color colorForVaultItem(VaultItemType type, ArcanaColors c) => switch (type) {
      VaultItemType.login => c.emerald,
      VaultItemType.card => c.sky,
      VaultItemType.identity => c.amber,
      VaultItemType.secureNote => c.coral,
    };

String subtitleForVaultItem(VaultItem item) {
  return switch (item) {
    LoginItem() => item.username.isNotEmpty
        ? item.username
        : (item.urls.isNotEmpty ? item.urls.first : 'Login'),
    CardItem() =>
      '•••• ${item.cardNumber.length >= 4 ? item.cardNumber.substring(item.cardNumber.length - 4) : item.cardNumber} · Expires ${item.expiryMonth}/${item.expiryYear}',
    IdentityItem() => [
        item.firstName ?? '',
        item.lastName ?? '',
      ].where((e) => e.isNotEmpty).join(' ').ifEmpty('Identity'),
    SecureNoteItem() => 'Secure note',
  };
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
