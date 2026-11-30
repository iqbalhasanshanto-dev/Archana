import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/vault_controller.dart';
import '../../core/storage/vault_models.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_inputs.dart';
import '../overview/overview_screen.dart';

enum VaultFilter {
  all,
  logins,
  cards,
  identities,
  notes,
  folders,
}

/// Matches Figma `20 · Arcana / Vault` (`1:1204`).
class VaultScreen extends StatefulWidget {
  const VaultScreen({
    super.key,
    required this.controller,
    required this.initialFilter,
    required this.onOpenItem,
    required this.onOpenFolder,
    required this.onOpenSettings,
    this.selectedItemId,
  });

  final VaultController controller;
  final VaultFilter initialFilter;
  final ValueChanged<VaultItem> onOpenItem;
  final ValueChanged<Folder> onOpenFolder;
  final VoidCallback onOpenSettings;
  final String? selectedItemId;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  final _searchCtrl = TextEditingController();
  late VaultFilter _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  @override
  void didUpdateWidget(covariant VaultScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialFilter != widget.initialFilter) {
      _filter = widget.initialFilter;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matchesQuery(VaultItem item, String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();
    if (item.name.toLowerCase().contains(q)) return true;
    return switch (item) {
      LoginItem() => item.username.toLowerCase().contains(q) ||
          item.urls.any((u) => u.toLowerCase().contains(q)),
      CardItem() => item.cardholderName.toLowerCase().contains(q) ||
          (item.brand?.toLowerCase().contains(q) ?? false),
      IdentityItem() =>
          (item.firstName?.toLowerCase().contains(q) ?? false) ||
              (item.lastName?.toLowerCase().contains(q) ?? false) ||
              (item.email?.toLowerCase().contains(q) ?? false),
      SecureNoteItem() => (item.notes?.toLowerCase().contains(q) ?? false),
    };
  }

  Future<void> _showMoreMenu() async {
    final c = context.arcana;
    final chosen = await showModalBottomSheet<VaultFilter>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(ArcanaRadii.sheet)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.badge_outlined, color: c.amber),
                title: Text(
                  'Identities',
                  style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                ),
                onTap: () => Navigator.pop(ctx, VaultFilter.identities),
              ),
              ListTile(
                leading: Icon(Icons.notes_rounded, color: c.coral),
                title: Text(
                  'Secure notes',
                  style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                ),
                onTap: () => Navigator.pop(ctx, VaultFilter.notes),
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _filter = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final allItems = widget.controller.items;
    final folders = widget.controller.folders;
    final q = _searchCtrl.text.trim();
    final visibleFolders = q.isEmpty
        ? folders
        : folders
            .where((f) => f.name.toLowerCase().contains(q.toLowerCase()))
            .toList();

    final filteredItems = allItems.where((item) {
      if (!_matchesQuery(item, q)) return false;
      return switch (_filter) {
        VaultFilter.all => true,
        VaultFilter.logins => item is LoginItem,
        VaultFilter.cards => item is CardItem,
        VaultFilter.identities => item is IdentityItem,
        VaultFilter.notes => item is SecureNoteItem,
        VaultFilter.folders => false,
      };
    }).toList();

    final favorites = filteredItems.where((e) => e.isFavorite).toList();
    final others = filteredItems.where((e) => !e.isFavorite).toList();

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
                    'Your vault',
                    style: ArcanaTextStyles.pageTitle(c.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${allItems.length} items · ${widget.controller.isCloudLinked ? widget.controller.syncStatusLabel : 'Encrypted locally'}',
                    style: ArcanaTextStyles.bodySmall(c.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Material(
              color: c.surfaceElevated,
              shape: CircleBorder(side: BorderSide(color: c.border)),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: widget.onOpenSettings,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.person_outline_rounded,
                    size: 21,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        ArcanaSearchBar(
          controller: _searchCtrl,
          hintText: 'Search your vault',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _FilterChip(
                label: 'All · ${allItems.length}',
                selected: _filter == VaultFilter.all,
                onTap: () => setState(() => _filter = VaultFilter.all),
              ),
              const SizedBox(width: 6),
              _FilterChip(
                label: 'Logins',
                selected: _filter == VaultFilter.logins,
                onTap: () => setState(() => _filter = VaultFilter.logins),
              ),
              const SizedBox(width: 6),
              _FilterChip(
                label: 'Cards',
                selected: _filter == VaultFilter.cards,
                onTap: () => setState(() => _filter = VaultFilter.cards),
              ),
              const SizedBox(width: 6),
              _FilterChip(
                label: 'Folders',
                selected: _filter == VaultFilter.folders,
                onTap: () => setState(() => _filter = VaultFilter.folders),
              ),
              const SizedBox(width: 6),
              _FilterChip(
                label: switch (_filter) {
                  VaultFilter.identities => 'Identities ⌄',
                  VaultFilter.notes => 'Notes ⌄',
                  _ => 'More ⌄',
                },
                selected: _filter == VaultFilter.identities ||
                    _filter == VaultFilter.notes,
                onTap: _showMoreMenu,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (_filter == VaultFilter.folders) ...[
          const ArcanaSectionEyebrow('FOLDERS'),
          const SizedBox(height: 12),
          if (visibleFolders.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(ArcanaRadii.card),
                border: Border.all(color: c.border),
              ),
              child: Text(
                q.isEmpty
                    ? 'No folders yet. Tap + to create your first folder.'
                    : 'No folders match "$q".',
                style: ArcanaTextStyles.bodySmall(c.textSecondary),
              ),
            )
          else
            for (final folder in visibleFolders) ...[
              VaultItemRow(
                icon: Icons.folder_outlined,
                title: folder.name,
                subtitle:
                    '${allItems.where((i) => i.folderId == folder.id).length} items',
                iconColor: c.accentText,
                iconBgColor: c.tintOf(c.accentText),
                onTap: () => widget.onOpenFolder(folder),
              ),
              const SizedBox(height: 10),
            ],
        ] else ...[
          if (_filter == VaultFilter.all && visibleFolders.isNotEmpty) ...[
            const ArcanaSectionEyebrow('FOLDERS'),
            const SizedBox(height: 10),
            SizedBox(
              height: 62,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: visibleFolders.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final folder = visibleFolders[index];
                  final count =
                      allItems.where((i) => i.folderId == folder.id).length;
                  return _FolderStripCard(
                    name: folder.name,
                    count: count,
                    onTap: () => widget.onOpenFolder(folder),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),
          ],
          if (favorites.isNotEmpty) ...[
            const ArcanaSectionEyebrow('FAVORITES'),
            const SizedBox(height: 12),
            for (final item in favorites) ...[
              _SelectableVaultRow(
                item: item,
                selected: widget.selectedItemId == item.id,
                onTap: () => widget.onOpenItem(item),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 12),
          ],
          if (others.isNotEmpty) ...[
            if (favorites.isNotEmpty) ...[
              const ArcanaSectionEyebrow('ALL ITEMS'),
              const SizedBox(height: 12),
            ],
            for (final item in others) ...[
              _SelectableVaultRow(
                item: item,
                selected: widget.selectedItemId == item.id,
                onTap: () => widget.onOpenItem(item),
              ),
              const SizedBox(height: 10),
            ],
          ],
          if (filteredItems.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(ArcanaRadii.card),
                border: Border.all(color: c.border),
              ),
              child: Text(
                q.isEmpty
                    ? 'No items in this category yet.'
                    : 'No items match "$q".',
                style: ArcanaTextStyles.bodySmall(c.textSecondary),
              ),
            ),
        ],
      ],
    );
  }
}

class _SelectableVaultRow extends StatelessWidget {
  const _SelectableVaultRow({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final VaultItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final accent = colorForVaultItem(item.itemType, c);
    return Container(
      decoration: selected
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.accentText, width: 1.5),
            )
          : null,
      child: VaultItemRow(
        icon: iconForVaultItem(item.itemType),
        title: item.name,
        subtitle: subtitleForVaultItem(item),
        iconColor: accent,
        iconBgColor: c.tintOf(accent),
        onTap: onTap,
      ),
    );
  }
}

class _FolderStripCard extends StatelessWidget {
  const _FolderStripCard({
    required this.name,
    required this.count,
    required this.onTap,
  });

  final String name;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.tintOf(c.accentText),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.folder_outlined,
                  size: 19,
                  color: c.accentText,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      name,
                      style: ArcanaTextStyles.bodySmall(c.textPrimary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    '$count items',
                    style: ArcanaTextStyles.caption(c.textSecondary),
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

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Material(
      color: selected ? c.accent : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ArcanaRadii.chip),
        side: BorderSide(color: selected ? c.accent : c.border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ArcanaRadii.chip),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: ArcanaTextStyles.primaryFont,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              color: selected ? c.onAccent : c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}
