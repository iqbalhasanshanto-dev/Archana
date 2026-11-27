import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/storage/vault_models.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_inputs.dart';
import '../overview/overview_screen.dart';

/// Matches Figma `26 · Create folder` (`1:2705` Dark, `1:1548` Light).
class CreateFolderScreen extends StatefulWidget {
  const CreateFolderScreen({
    super.key,
    required this.controller,
  });

  final VaultController controller;

  @override
  State<CreateFolderScreen> createState() => _CreateFolderScreenState();
}

class _CreateFolderScreenState extends State<CreateFolderScreen> {
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String? _nameError;
  String _selectedColor = '#C6FF3A';

  static const _colors = <({String label, String hex})>[
    (label: 'Lime · Arcana default', hex: '#C6FF3A'),
    (label: 'Slate · Neutral', hex: '#A3A79B'),
    (label: 'Amber · Priority', hex: '#F5B041'),
    (label: 'Sky · Work', hex: '#64B5F6'),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      setState(() => _nameError = 'Folder name is required.');
      return;
    }
    final folder = await widget.controller.saveFolder(
      name: _nameCtrl.text,
      description: _descCtrl.text,
      colorHex: _selectedColor,
    );
    if (mounted) {
      Navigator.of(context).pop(folder);
    }
  }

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
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: ArcanaHeader(
                    title: 'Create folder',
                    subtitle: 'A little order. A clearer vault.',
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    children: [
                      const ArcanaSectionEyebrow('FOLDER DETAILS'),
                      const SizedBox(height: 12),
                      ArcanaTextField(
                        controller: _nameCtrl,
                        label: 'Folder name *',
                        hintText: 'Personal',
                        helperText:
                            'Use a name you’ll recognize across your vault.',
                        errorText: _nameError,
                      ),
                      const SizedBox(height: 16),
                      ArcanaTextField(
                        controller: _descCtrl,
                        label: 'Description · Optional',
                        hintText: 'Everyday essentials',
                      ),
                      const SizedBox(height: 24),
                      const ArcanaSectionEyebrow('APPEARANCE'),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: c.border),
                        ),
                        child: Column(
                          children: [
                            for (final opt in _colors)
                              InkWell(
                                onTap: () =>
                                    setState(() => _selectedColor = opt.hex),
                                borderRadius: BorderRadius.circular(12),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                    horizontal: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 14,
                                        height: 14,
                                        decoration: BoxDecoration(
                                          color: _parseHex(opt.hex),
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          opt.label,
                                          style: ArcanaTextStyles.bodySmall(
                                            c.textPrimary,
                                          ),
                                        ),
                                      ),
                                      if (_selectedColor == opt.hex)
                                        Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                          color: c.accentText,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      ArcanaPrimaryButton(
                        label: 'Create folder',
                        onPressed: _save,
                      ),
                      const ArcanaEncryptionFooter(),
                      const SizedBox(height: 24),
                    ],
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

/// Matches Figma `27 · Choose folder` (`1:2741` Dark, `1:1584` Light).
class ChooseFolderScreen extends StatefulWidget {
  const ChooseFolderScreen({
    super.key,
    required this.controller,
    this.selectedFolderId,
  });

  final VaultController controller;
  final String? selectedFolderId;

  @override
  State<ChooseFolderScreen> createState() => _ChooseFolderScreenState();
}

class _ChooseFolderScreenState extends State<ChooseFolderScreen> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final q = _searchCtrl.text.trim().toLowerCase();
    final folders = widget.controller.folders
        .where((f) => q.isEmpty || f.name.toLowerCase().contains(q))
        .toList();

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ArcanaHeader(
                    title: 'Choose folder',
                    subtitle: 'Keep everything in the right place.',
                    trailing: TextButton(
                      onPressed: () async {
                        final created =
                            await Navigator.of(context).push<Folder>(
                          MaterialPageRoute<Folder>(
                            builder: (_) => CreateFolderScreen(
                              controller: widget.controller,
                            ),
                          ),
                        );
                        if (created != null && context.mounted) {
                          Navigator.of(context).pop(created);
                        }
                      },
                      child: Text(
                        '+ New',
                        style: ArcanaTextStyles.bodySmall(c.accentText),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ArcanaSearchBar(
                    controller: _searchCtrl,
                    hintText: 'Search by folder name',
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: folders.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (ctx, idx) {
                      final folder = folders[idx];
                      final isSelected = folder.id == widget.selectedFolderId;
                      return VaultItemRow(
                        icon: Icons.folder_outlined,
                        title: folder.name,
                        subtitle: folder.description ?? 'Encrypted folder',
                        trailing: isSelected
                            ? Icon(Icons.check_rounded, color: c.accentText)
                            : null,
                        onTap: () => Navigator.of(context).pop(folder),
                      );
                    },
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

/// Matches Figma `37 · Personal folder` (`1:3527`) & `39 · Folder ready` (`1:2674`).
class FolderDetailScreen extends StatelessWidget {
  const FolderDetailScreen({
    super.key,
    required this.controller,
    required this.folder,
    required this.onOpenItem,
    required this.onAddFirstItem,
  });

  final VaultController controller;
  final Folder folder;
  final ValueChanged<VaultItem> onOpenItem;
  final VoidCallback onAddFirstItem;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final folderItems =
        controller.items.where((i) => i.folderId == folder.id).toList();

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ArcanaHeader(
                    title: folder.name,
                    subtitle:
                        '${folderItems.length} items · Only you can access this folder.',
                  ),
                ),
                Expanded(
                  child: folderItems.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: c.iconTileBg,
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Icon(
                                  Icons.folder_open_rounded,
                                  size: 32,
                                  color: c.accentText,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                folder.name,
                                style: ArcanaTextStyles.headerTitle(
                                  c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                folder.description ??
                                    'Add your first login, card, identity, or secure note.',
                                textAlign: TextAlign.center,
                                style: ArcanaTextStyles.bodySmall(
                                  c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 24),
                              ArcanaPrimaryButton(
                                label: '+ Add your first item',
                                onPressed: onAddFirstItem,
                              ),
                              const ArcanaEncryptionFooter(),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                          itemCount: folderItems.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            final item = folderItems[idx];
                            return VaultItemRow(
                              icon: iconForVaultItem(item.itemType),
                              title: item.name,
                              subtitle: subtitleForVaultItem(item),
                              onTap: () => onOpenItem(item),
                            );
                          },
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

Color _parseHex(String hex) {
  final clean = hex.replaceAll('#', '');
  return Color(int.parse('FF$clean', radix: 16));
}
