import 'dart:ui';

import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/vault_controller.dart';
import 'arcana_logo.dart';

/// Quick creation types accessible from the `+` FAB menu & `25 · Add item` sheet.
enum QuickCreateAction {
  login,
  card,
  identity,
  secureNote,
  folder,
}

/// Floating pill navigation bar (`Overview · Vault · Generator`) + `+` FAB
/// matching Figma `09`, `20`, `21`, `23`.
class ArcanaBottomNavBar extends StatelessWidget {
  const ArcanaBottomNavBar({
    super.key,
    required this.currentTab,
    required this.onSelectTab,
    required this.onTapAdd,
    this.isAddMenuOpen = false,
  });

  final ArcanaTab currentTab;
  final ValueChanged<ArcanaTab> onSelectTab;
  final VoidCallback onTapAdd;
  final bool isAddMenuOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final isLight = Theme.of(context).brightness == Brightness.light;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: ArcanaSpacing.pillNavWidth,
              ),
              child: Container(
                height: ArcanaSpacing.pillNavHeight,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: c.navPillBg,
                  borderRadius: BorderRadius.circular(36),
                  border: Border.all(color: c.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isLight ? 0.08 : 0.4),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final tabWidth = constraints.maxWidth / 3;
                    final activeIndex = switch (currentTab) {
                      ArcanaTab.overview => 0,
                      ArcanaTab.vault => 1,
                      ArcanaTab.generator => 2,
                    };
                    return Stack(
                      children: [
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          left: activeIndex * tabWidth,
                          top: 0,
                          bottom: 0,
                          width: tabWidth,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.accent,
                              borderRadius: BorderRadius.circular(29),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            _NavPillItem(
                              icon: Icons.home_outlined,
                              activeIcon: Icons.home_rounded,
                              label: 'Overview',
                              selected: currentTab == ArcanaTab.overview,
                              onTap: () => onSelectTab(ArcanaTab.overview),
                            ),
                            _NavPillItem(
                              icon: Icons.shield_outlined,
                              activeIcon: Icons.shield_rounded,
                              label: 'Vault',
                              selected: currentTab == ArcanaTab.vault,
                              onTap: () => onSelectTab(ArcanaTab.vault),
                            ),
                            _NavPillItem(
                              icon: Icons.bolt_outlined,
                              activeIcon: Icons.bolt_rounded,
                              label: 'Generator',
                              selected: currentTab == ArcanaTab.generator,
                              onTap: () => onSelectTab(ArcanaTab.generator),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Material(
            color: c.accent,
            shape: const CircleBorder(),
            elevation: isLight ? 4 : 0,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTapAdd,
              child: SizedBox(
                width: ArcanaSpacing.fabSize,
                height: ArcanaSpacing.fabSize,
                child: AnimatedRotation(
                  turns: isAddMenuOpen ? 0.125 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.add_rounded,
                    size: 28,
                    color: c.onAccent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavPillItem extends StatelessWidget {
  const _NavPillItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final fg = selected ? c.onAccent : c.textSecondary;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(29),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(29),
          child: SizedBox(
            height: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? activeIcon : icon,
                  size: 20,
                  color: fg,
                ),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      style: TextStyle(
                        fontFamily: ArcanaTextStyles.primaryFont,
                        fontSize: 11,
                        fontWeight:
                            selected ? FontWeight.w500 : FontWeight.w400,
                        color: fg,
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating Quick Action Menu (`212×292`) matching Dark `09 · Overview` (`1:282`).
class QuickActionMenuOverlay extends StatelessWidget {
  const QuickActionMenuOverlay({
    super.key,
    required this.onDismiss,
    required this.onSelect,
  });

  final VoidCallback onDismiss;
  final ValueChanged<QuickCreateAction> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final isLight = Theme.of(context).brightness == Brightness.light;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: onDismiss,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: ColoredBox(
                  color: isLight
                      ? const Color(0x52181A13)
                      : const Color(0x88000000),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 24,
          bottom: 104,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.92, end: 1.0),
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            builder: (context, scale, child) {
              return Transform.scale(
                scale: scale,
                alignment: Alignment.bottomRight,
                child: child,
              );
            },
            child: Container(
              width: 212,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(ArcanaRadii.card),
                border: Border.all(color: c.borderStrong),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isLight ? 0.12 : 0.45),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _QuickActionTile(
                    icon: Icons.north_east_rounded,
                    label: 'Login',
                    iconColor: c.emerald,
                    onTap: () => onSelect(QuickCreateAction.login),
                  ),
                  _QuickActionTile(
                    icon: Icons.credit_card_outlined,
                    label: 'Card',
                    iconColor: c.sky,
                    onTap: () => onSelect(QuickCreateAction.card),
                  ),
                  _QuickActionTile(
                    icon: Icons.badge_outlined,
                    label: 'Identity',
                    iconColor: c.amber,
                    onTap: () => onSelect(QuickCreateAction.identity),
                  ),
                  _QuickActionTile(
                    icon: Icons.notes_rounded,
                    label: 'Secure note',
                    iconColor: c.coral,
                    onTap: () => onSelect(QuickCreateAction.secureNote),
                  ),
                  _QuickActionTile(
                    icon: Icons.create_new_folder_outlined,
                    label: 'Folder',
                    iconColor: c.accentText,
                    onTap: () => onSelect(QuickCreateAction.folder),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final fg = iconColor ?? c.accentText;
    final bg = iconColor != null ? c.tintOf(iconColor!) : c.iconTileBg;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 54,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(ArcanaRadii.iconTile),
                ),
                child: Icon(icon, size: 20, color: fg),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet matching Figma `25 · Add item` (`1:1509`).
Future<QuickCreateAction?> showAddItemSheet(BuildContext context) {
  final c = context.arcana;
  return showModalBottomSheet<QuickCreateAction>(
    context: context,
    isScrollControlled: true,
    backgroundColor: c.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(ArcanaRadii.sheet)),
    ),
    builder: (ctx) {
      return SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add to your vault',
                            style: ArcanaTextStyles.headerTitle(c.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'What would you like to keep safe?',
                            style: ArcanaTextStyles.caption(c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: c.textSecondary),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _SheetOption(
                  icon: Icons.north_east_rounded,
                  title: 'Login',
                  subtitle: 'Usernames, passwords, and websites',
                  iconColor: c.emerald,
                  onTap: () => Navigator.pop(ctx, QuickCreateAction.login),
                ),
                const SizedBox(height: 10),
                _SheetOption(
                  icon: Icons.credit_card_outlined,
                  title: 'Card',
                  subtitle: 'Scan a card or enter it yourself',
                  iconColor: c.sky,
                  onTap: () => Navigator.pop(ctx, QuickCreateAction.card),
                ),
                const SizedBox(height: 10),
                _SheetOption(
                  icon: Icons.badge_outlined,
                  title: 'Identity',
                  subtitle: 'Personal details, passport, or ID',
                  iconColor: c.amber,
                  onTap: () => Navigator.pop(ctx, QuickCreateAction.identity),
                ),
                const SizedBox(height: 10),
                _SheetOption(
                  icon: Icons.notes_rounded,
                  title: 'Secure note',
                  subtitle: 'Private notes and custom fields',
                  iconColor: c.coral,
                  onTap: () => Navigator.pop(ctx, QuickCreateAction.secureNote),
                ),
                const SizedBox(height: 10),
                _SheetOption(
                  icon: Icons.create_new_folder_outlined,
                  title: 'Folder',
                  subtitle: 'Give your vault a little structure',
                  iconColor: c.accentText,
                  onTap: () => Navigator.pop(ctx, QuickCreateAction.folder),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _SheetOption extends StatelessWidget {
  const _SheetOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final fg = iconColor ?? c.accentText;
    final bg = iconColor != null ? c.tintOf(iconColor!) : c.iconTileBg;
    return Material(
      color: c.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(ArcanaRadii.iconTile),
                ),
                child: Icon(icon, size: 20, color: fg),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ArcanaTextStyles.bodyMedium(c.textPrimary)),
                    Text(
                      subtitle,
                      style: ArcanaTextStyles.caption(c.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: c.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Persistent macOS desktop navigation sidebar using exact Figma tokens.
class ArcanaDesktopSidebar extends StatelessWidget {
  const ArcanaDesktopSidebar({
    super.key,
    required this.currentTab,
    required this.onSelectTab,
    required this.onOpenSecurityCenter,
    required this.onOpenActivity,
    required this.onOpenSettings,
    required this.onTapAdd,
    required this.onLockVault,
    required this.userName,
  });

  final ArcanaTab currentTab;
  final ValueChanged<ArcanaTab> onSelectTab;
  final VoidCallback onOpenSecurityCenter;
  final VoidCallback onOpenActivity;
  final VoidCallback onOpenSettings;
  final VoidCallback onTapAdd;
  final VoidCallback onLockVault;
  final String userName;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const ArcanaLogoMark(size: 36),
                  const SizedBox(width: 12),
                  Text('Arcana', style: ArcanaTextStyles.sectionTitle(c.textPrimary)),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton.icon(
                  onPressed: onTapAdd,
                  icon: Icon(Icons.add_rounded, color: c.onAccent, size: 20),
                  label: Text('New item', style: ArcanaTextStyles.ctaLabel(c.onAccent)),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _SidebarItem(
                icon: Icons.home_outlined,
                label: 'Overview',
                selected: currentTab == ArcanaTab.overview,
                onTap: () => onSelectTab(ArcanaTab.overview),
              ),
              _SidebarItem(
                icon: Icons.shield_outlined,
                label: 'Vault',
                selected: currentTab == ArcanaTab.vault,
                onTap: () => onSelectTab(ArcanaTab.vault),
              ),
              _SidebarItem(
                icon: Icons.bolt_outlined,
                label: 'Generator',
                selected: currentTab == ArcanaTab.generator,
                onTap: () => onSelectTab(ArcanaTab.generator),
              ),
              const SizedBox(height: 16),
              Divider(color: c.border),
              const SizedBox(height: 12),
              _SidebarItem(
                icon: Icons.verified_user_outlined,
                label: 'Security center',
                selected: false,
                onTap: onOpenSecurityCenter,
              ),
              _SidebarItem(
                icon: Icons.history_rounded,
                label: 'All activity',
                selected: false,
                onTap: onOpenActivity,
              ),
              _SidebarItem(
                icon: Icons.settings_outlined,
                label: 'Settings',
                selected: false,
                onTap: onOpenSettings,
              ),
              const Spacer(),
              Divider(color: c.border),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      userName,
                      style: ArcanaTextStyles.bodySmall(c.textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Lock vault',
                    icon: Icon(Icons.lock_outline_rounded, color: c.textSecondary),
                    onPressed: onLockVault,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected ? c.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: selected ? c.onAccent : c.textSecondary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: ArcanaTextStyles.bodySmall(
                      selected ? c.onAccent : c.textPrimary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
