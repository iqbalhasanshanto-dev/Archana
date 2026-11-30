import 'package:flutter/material.dart';

import '../core/storage/vault_models.dart';
import '../features/activity/all_activity_screen.dart';
import '../features/activity/notifications_screen.dart';
import '../features/generator/generator_screen.dart';
import '../features/overview/overview_screen.dart';
import '../features/security_center/security_center_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/vault/folder_screens.dart';
import '../features/vault/item_detail_screens.dart';
import '../features/vault/item_editor_screens.dart';
import '../features/vault/vault_screen.dart';
import '../shared/widgets/arcana_nav.dart';
import 'theme/arcana_tokens.dart';
import 'theme/responsive.dart';
import 'vault_controller.dart';

/// Main unlocked shell adapting between mobile floating pill nav (`412px`) and
/// macOS desktop sidebar + split-pane detail layout (`>= 840px`).
class ArcanaShell extends StatefulWidget {
  const ArcanaShell({
    super.key,
    required this.controller,
  });

  final VaultController controller;

  @override
  State<ArcanaShell> createState() => _ArcanaShellState();
}

class _ArcanaShellState extends State<ArcanaShell> {
  VaultFilter _vaultFilter = VaultFilter.all;
  bool _quickMenuOpen = false;
  String? _selectedDesktopItemId;

  Future<void> _handleQuickAction(QuickCreateAction action) async {
    setState(() => _quickMenuOpen = false);

    if (action == QuickCreateAction.folder) {
      await Navigator.of(context).push<Folder>(
        MaterialPageRoute<Folder>(
          builder: (_) => CreateFolderScreen(controller: widget.controller),
        ),
      );
      return;
    }

    final type = switch (action) {
      QuickCreateAction.login => VaultItemType.login,
      QuickCreateAction.card => VaultItemType.card,
      QuickCreateAction.identity => VaultItemType.identity,
      QuickCreateAction.secureNote => VaultItemType.secureNote,
      QuickCreateAction.folder => VaultItemType.login,
    };

    final saved = await Navigator.of(context).push<VaultItem>(
      MaterialPageRoute<VaultItem>(
        builder: (_) => ItemEditorScreen(
          controller: widget.controller,
          itemType: type,
        ),
      ),
    );
    if (saved != null && mounted) {
      setState(() => _selectedDesktopItemId = saved.id);
    }
  }

  Future<void> _openCreateChooser() async {
    final action = await showAddItemSheet(context);
    if (action != null && mounted) {
      await _handleQuickAction(action);
    }
  }

  void _openItem(VaultItem item) {
    if (ArcanaResponsive.isDesktop(context) &&
        widget.controller.currentTab == ArcanaTab.vault) {
      setState(() => _selectedDesktopItemId = item.id);
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _LiveItemDetailRoute(
          controller: widget.controller,
          itemId: item.id,
          onEdit: () => _editItem(item),
        ),
      ),
    );
  }

  Future<void> _editItem(VaultItem item) async {
    await Navigator.of(context).push<VaultItem>(
      MaterialPageRoute<VaultItem>(
        builder: (_) => ItemEditorScreen(
          controller: widget.controller,
          itemType: item.itemType,
          existingItem: item,
        ),
      ),
    );
  }

  void _openFolder(Folder folder) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: widget.controller,
          builder: (ctx, _) => FolderDetailScreen(
            controller: widget.controller,
            folder: folder,
            onOpenItem: _openItem,
            onAddFirstItem: () async {
              final action = await showAddItemSheet(ctx);
              if (action != null && ctx.mounted) {
                await _handleQuickAction(action);
              }
            },
          ),
        ),
      ),
    );
  }

  void _openNotifications() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NotificationsScreen(
          controller: widget.controller,
          onOpenSecurityCenter: _openSecurityCenter,
          onOpenSettings: _openSettings,
        ),
      ),
    );
  }

  void _openSecurityCenter() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SecurityCenterScreen(
          controller: widget.controller,
          onEditLogin: _editItem,
        ),
      ),
    );
  }

  void _openActivity() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AllActivityScreen(controller: widget.controller),
      ),
    );
  }

  void _openSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          controller: widget.controller,
          onOpenActivity: _openActivity,
          onOpenSecurityCenter: _openSecurityCenter,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final isDesktop = ArcanaResponsive.isDesktop(context);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final tab = widget.controller.currentTab;
        final selectedItem = _selectedDesktopItemId != null
            ? widget.controller.items
                .where((i) => i.id == _selectedDesktopItemId)
                .firstOrNull
            : widget.controller.items.firstOrNull;

        final mainContent = switch (tab) {
          ArcanaTab.overview => OverviewScreen(
              controller: widget.controller,
              onOpenNotifications: _openNotifications,
              onOpenSettings: _openSettings,
              onOpenSecurityCenter: _openSecurityCenter,
              onOpenVaultWithFilter: (type) {
                setState(() {
                  _vaultFilter = switch (type) {
                    VaultItemType.login => VaultFilter.logins,
                    VaultItemType.card => VaultFilter.cards,
                    VaultItemType.identity => VaultFilter.identities,
                    VaultItemType.secureNote => VaultFilter.notes,
                    null => VaultFilter.all,
                  };
                });
                widget.controller.setTab(ArcanaTab.vault);
              },
              onOpenItem: _openItem,
            ),
          ArcanaTab.vault => VaultScreen(
              controller: widget.controller,
              initialFilter: _vaultFilter,
              onOpenItem: _openItem,
              onOpenFolder: _openFolder,
              onOpenSettings: _openSettings,
              selectedItemId: isDesktop ? selectedItem?.id : null,
            ),
          ArcanaTab.generator => GeneratorScreen(
              generator: widget.controller.passwordGenerator,
              onOpenSettings: _openSettings,
              clipboardGuard: widget.controller.clipboardGuard,
              clipboardClearSeconds: widget.controller.clipboardClearSeconds,
            ),
        };

        if (isDesktop) {
          return Scaffold(
            body: Row(
              children: [
                ArcanaDesktopSidebar(
                  currentTab: tab,
                  onSelectTab: widget.controller.setTab,
                  onOpenSecurityCenter: _openSecurityCenter,
                  onOpenActivity: _openActivity,
                  onOpenSettings: _openSettings,
                  onTapAdd: _openCreateChooser,
                  onLockVault: widget.controller.lockVault,
                  userName: widget.controller.userFullName,
                ),
                Expanded(
                  child: tab == ArcanaTab.vault
                      ? Row(
                          children: [
                            Expanded(flex: 5, child: mainContent),
                            VerticalDivider(width: 1, color: c.border),
                            Expanded(
                              flex: 6,
                              child: selectedItem == null
                                  ? Center(
                                      child: Text(
                                        'Select an item to view details.',
                                        style: ArcanaTextStyles.bodyMedium(
                                          c.textSecondary,
                                        ),
                                      ),
                                    )
                                  : ItemDetailScreen(
                                      key: ValueKey(selectedItem.id),
                                      controller: widget.controller,
                                      item: selectedItem,
                                      embedded: true,
                                      onEdit: () => _editItem(selectedItem),
                                    ),
                            ),
                          ],
                        )
                      : Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: mainContent,
                          ),
                        ),
                ),
              ],
            ),
          );
        }

        return Scaffold(
          body: SafeArea(
            child: Stack(
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: ArcanaResponsive.mobileMaxContentWidth,
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) {
                        final slide = Tween<Offset>(
                          begin: const Offset(0, 0.02),
                          end: Offset.zero,
                        ).animate(animation);
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: slide,
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey<ArcanaTab>(tab),
                        child: mainContent,
                      ),
                    ),
                  ),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  reverseDuration: const Duration(milliseconds: 160),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: _quickMenuOpen
                      ? QuickActionMenuOverlay(
                          key: const ValueKey('quick-menu-open'),
                          onDismiss: () =>
                              setState(() => _quickMenuOpen = false),
                          onSelect: _handleQuickAction,
                        )
                      : const SizedBox.shrink(
                          key: ValueKey('quick-menu-closed'),
                        ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ArcanaBottomNavBar(
                    currentTab: tab,
                    isAddMenuOpen: _quickMenuOpen,
                    onSelectTab: (next) {
                      setState(() => _quickMenuOpen = false);
                      widget.controller.setTab(next);
                    },
                    onTapAdd: () =>
                        setState(() => _quickMenuOpen = !_quickMenuOpen),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _LiveItemDetailRoute extends StatelessWidget {
  const _LiveItemDetailRoute({
    required this.controller,
    required this.itemId,
    required this.onEdit,
  });

  final VaultController controller;
  final String itemId;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final item =
            controller.items.where((e) => e.id == itemId).firstOrNull;
        if (item == null) {
          return const SizedBox.shrink();
        }
        return ItemDetailScreen(
          controller: controller,
          item: item,
          onEdit: onEdit,
        );
      },
    );
  }
}
