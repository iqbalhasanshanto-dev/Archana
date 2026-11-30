import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/platform/auto_lock_manager.dart';
import '../../core/storage/vault_portability.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_inputs.dart';

/// Matches Figma `24 · Arcana / Settings` (`1:737` Dark, `1:1431` Light).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    required this.onOpenActivity,
    required this.onOpenSecurityCenter,
  });

  final VaultController controller;
  final VoidCallback onOpenActivity;
  final VoidCallback onOpenSecurityCenter;

  Future<void> _showThemePicker(BuildContext context) async {
    final c = context.arcana;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(ArcanaRadii.sheet)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Appearance',
                style: ArcanaTextStyles.headerTitle(c.textPrimary),
              ),
              const SizedBox(height: 12),
              for (final opt in [
                (ThemeMode.dark, 'Dark'),
                (ThemeMode.light, 'Light'),
                (ThemeMode.system, 'Use device settings'),
              ])
                ListTile(
                  title: Text(
                    opt.$2,
                    style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                  ),
                  trailing: controller.themeMode == opt.$1
                      ? Icon(Icons.check_rounded, color: c.accentText)
                      : null,
                  onTap: () {
                    controller.setThemeMode(opt.$1);
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showChangePasswordDialog(BuildContext context) async {
    final c = context.arcana;
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Change master password',
          style: ArcanaTextStyles.sectionTitle(c.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ArcanaTextField(
              controller: currentCtrl,
              label: 'Current master password',
              obscureText: true,
              showVisibilityToggle: true,
            ),
            const SizedBox(height: 12),
            ArcanaTextField(
              controller: newCtrl,
              label: 'New master password',
              hintText: 'At least 12 characters',
              obscureText: true,
              showVisibilityToggle: true,
            ),
            const SizedBox(height: 12),
            ArcanaTextField(
              controller: confirmCtrl,
              label: 'Confirm new password',
              obscureText: true,
              showVisibilityToggle: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () async {
              if (newCtrl.text.length < 12 ||
                  newCtrl.text != confirmCtrl.text) {
                return;
              }
              final ok = await controller.changeMasterPassword(
                currentPassword: currentCtrl.text,
                newPassword: newCtrl.text,
              );
              if (ctx.mounted) {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? 'Master password rotated without re-encrypting items.'
                          : (controller.lastError ?? 'Rotation failed.'),
                    ),
                  ),
                );
              }
            },
            style: FilledButton.styleFrom(backgroundColor: c.accent),
            child: Text('Update', style: TextStyle(color: c.onAccent)),
          ),
        ],
      ),
    );
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
  }

  Future<void> _showAutoLockPicker(BuildContext context) async {
    final c = context.arcana;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(ArcanaRadii.sheet)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Auto-lock timer',
                style: ArcanaTextStyles.headerTitle(c.textPrimary),
              ),
              const SizedBox(height: 12),
              for (final option in AutoLockTimeout.values)
                ListTile(
                  title: Text(
                    option.label,
                    style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                  ),
                  trailing: controller.autoLockTimeout == option
                      ? Icon(Icons.check_rounded, color: c.accentText)
                      : null,
                  onTap: () async {
                    await controller.setAutoLockTimeout(option);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showClipboardTimerPicker(BuildContext context) async {
    final c = context.arcana;
    const options = <int>[15, 30, 60, 120];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(ArcanaRadii.sheet)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Clipboard auto-clear',
                style: ArcanaTextStyles.headerTitle(c.textPrimary),
              ),
              const SizedBox(height: 12),
              for (final seconds in options)
                ListTile(
                  title: Text(
                    'After $seconds seconds',
                    style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                  ),
                  trailing: controller.clipboardClearSeconds == seconds
                      ? Icon(Icons.check_rounded, color: c.accentText)
                      : null,
                  onTap: () async {
                    await controller.setClipboardClearSeconds(seconds);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleBiometrics(BuildContext context, bool enable) async {
    if (!enable) {
      await controller.disableBiometricUnlock();
      return;
    }
    final ok = await controller.enableBiometricUnlock();
    if (!context.mounted) return;
    if (!ok && controller.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(controller.lastError!)),
      );
    } else if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${controller.biometricType.displayName} unlock enabled.',
          ),
        ),
      );
    }
  }

  Future<void> _showWorkerUrlDialog(BuildContext context) async {
    final c = context.arcana;
    final urlCtrl = TextEditingController(text: controller.cloudBaseUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Cloud sync server',
          style: ArcanaTextStyles.sectionTitle(c.textPrimary),
        ),
        content: ArcanaTextField(
          controller: urlCtrl,
          label: 'Cloudflare Worker URL',
          hintText: 'http://127.0.0.1:8787',
          keyboardType: TextInputType.url,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () async {
              await controller.setCloudBaseUrl(urlCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            style: FilledButton.styleFrom(backgroundColor: c.accent),
            child: Text('Save', style: TextStyle(color: c.onAccent)),
          ),
        ],
      ),
    );
    urlCtrl.dispose();
  }

  Future<void> _showLinkCloudDialog(BuildContext context) async {
    final c = context.arcana;
    final pwCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: controller.cloudBaseUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Enable cloud sync',
          style: ArcanaTextStyles.sectionTitle(c.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Only encrypted vault blobs and wrapped keys leave your device.',
              style: ArcanaTextStyles.caption(c.textSecondary),
            ),
            const SizedBox(height: 12),
            ArcanaTextField(
              controller: urlCtrl,
              label: 'Cloudflare Worker URL',
              hintText: 'http://127.0.0.1:8787',
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 12),
            ArcanaTextField(
              controller: pwCtrl,
              label: 'Confirm master password',
              obscureText: true,
              showVisibilityToggle: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () async {
              final ok = await controller.linkCloudAccount(
                masterPassword: pwCtrl.text,
                baseUrl: urlCtrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    ok
                        ? 'Cloud sync linked & encrypted vault synchronized.'
                        : (controller.lastError ?? 'Unable to link sync.'),
                  ),
                ),
              );
            },
            style: FilledButton.styleFrom(backgroundColor: c.accent),
            child: Text('Link & Sync', style: TextStyle(color: c.onAccent)),
          ),
        ],
      ),
    );
    pwCtrl.dispose();
    urlCtrl.dispose();
  }

  Future<void> _showDevicesSheet(BuildContext context) async {
    final c = context.arcana;
    await controller.refreshDevices();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(ArcanaRadii.sheet)),
      ),
      builder: (ctx) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final devices = controller.connectedDevices;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Connected devices',
                    style: ArcanaTextStyles.headerTitle(c.textPrimary),
                  ),
                  const SizedBox(height: 12),
                  if (devices.isEmpty)
                    Text(
                      'No synced devices found.',
                      style: ArcanaTextStyles.bodySmall(c.textSecondary),
                    )
                  else
                    for (final d in devices)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          d.platform == 'android'
                              ? Icons.smartphone_rounded
                              : Icons.laptop_mac_rounded,
                          color: c.accentText,
                        ),
                        title: Text(
                          d.isCurrent
                              ? '${d.deviceName} (This device)'
                              : d.deviceName,
                          style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                        ),
                        subtitle: Text(
                          d.platform,
                          style: ArcanaTextStyles.caption(c.textSecondary),
                        ),
                        trailing: d.isCurrent
                            ? null
                            : TextButton(
                                onPressed: () => controller.revokeDevice(d.id),
                                child: Text(
                                  'Revoke',
                                  style: TextStyle(color: c.danger),
                                ),
                              ),
                      ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showExportArcanaDialog(BuildContext context) async {
    final c = context.arcana;
    final passCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    var busy = false;
    String? err;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(
              'Export encrypted .arcana backup',
              style: ArcanaTextStyles.sectionTitle(c.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Protected with Argon2id + XChaCha20-Poly1305. Store this passphrase safely; Arcana cannot recover it.',
                    style: ArcanaTextStyles.bodySmall(c.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: passCtrl,
                    label: 'Backup passphrase',
                    obscureText: true,
                    showVisibilityToggle: true,
                  ),
                  const SizedBox(height: 10),
                  ArcanaTextField(
                    controller: confirmCtrl,
                    label: 'Confirm passphrase',
                    obscureText: true,
                    showVisibilityToggle: true,
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!, style: ArcanaTextStyles.caption(c.danger)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        final p1 = passCtrl.text;
                        final p2 = confirmCtrl.text;
                        if (p1.length < 8) {
                          setDialogState(() {
                            err = 'Use at least 8 characters.';
                          });
                          return;
                        }
                        if (p1 != p2) {
                          setDialogState(() {
                            err = 'Passphrases do not match.';
                          });
                          return;
                        }
                        setDialogState(() {
                          busy = true;
                          err = null;
                        });
                        try {
                          final archive =
                              await controller.exportEncryptedBackup(p1);
                          final dir = await getApplicationDocumentsDirectory();
                          final stamp = DateTime.now()
                              .toUtc()
                              .toIso8601String()
                              .replaceAll(':', '-');
                          final outFile = File(
                            p.join(dir.path, 'arcana-backup-$stamp.arcana'),
                          );
                          await outFile.writeAsString(archive, flush: true);
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          if (!context.mounted) return;
                          await showDialog<void>(
                            context: context,
                            builder: (doneCtx) => AlertDialog(
                              title: Text(
                                'Encrypted backup saved',
                                style: ArcanaTextStyles.sectionTitle(
                                  c.textPrimary,
                                ),
                              ),
                              content: Text(
                                'Saved locally to:\n${outFile.path}',
                                style: ArcanaTextStyles.bodySmall(
                                  c.textSecondary,
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: archive),
                                    );
                                    if (!doneCtx.mounted) return;
                                    Navigator.of(doneCtx).pop();
                                  },
                                  child: const Text('Copy JSON'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.of(doneCtx).pop(),
                                  child: const Text('Done'),
                                ),
                              ],
                            ),
                          );
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            busy = false;
                            err = e.toString();
                          });
                        }
                      },
                child: Text(busy ? 'Encrypting…' : 'Export'),
              ),
            ],
          ),
        ),
      );
    } finally {
      passCtrl.dispose();
      confirmCtrl.dispose();
    }
  }

  Future<void> _showImportArcanaDialog(BuildContext context) async {
    final c = context.arcana;
    final pathOrJsonCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    var busy = false;
    String? err;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(
              'Restore .arcana backup',
              style: ArcanaTextStyles.sectionTitle(c.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Paste the .arcana file path on disk or the encrypted JSON text below.',
                    style: ArcanaTextStyles.bodySmall(c.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: pathOrJsonCtrl,
                    label: '.arcana path or JSON',
                    multiline: true,
                  ),
                  const SizedBox(height: 10),
                  ArcanaTextField(
                    controller: passCtrl,
                    label: 'Backup passphrase',
                    obscureText: true,
                    showVisibilityToggle: true,
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!, style: ArcanaTextStyles.caption(c.danger)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        final rawInput = pathOrJsonCtrl.text.trim();
                        if (rawInput.isEmpty || passCtrl.text.isEmpty) {
                          setDialogState(() {
                            err = 'Backup data and passphrase are required.';
                          });
                          return;
                        }
                        setDialogState(() {
                          busy = true;
                          err = null;
                        });
                        try {
                          var archiveText = rawInput;
                          if (!rawInput.startsWith('{')) {
                            final f = File(rawInput);
                            if (await f.exists()) {
                              archiveText = await f.readAsString();
                            }
                          }
                          final res = await controller.importEncryptedBackup(
                            archiveJsonText: archiveText,
                            passphrase: passCtrl.text,
                          );
                          if (!ctx.mounted) return;
                          Navigator.of(ctx).pop();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Imported ${res.importedItems} item(s) and ${res.importedFolders} folder(s).',
                              ),
                            ),
                          );
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            busy = false;
                            err = e.toString();
                          });
                        }
                      },
                child: Text(busy ? 'Decrypting…' : 'Restore'),
              ),
            ],
          ),
        ),
      );
    } finally {
      pathOrJsonCtrl.dispose();
      passCtrl.dispose();
    }
  }

  Future<void> _showThirdPartyImportDialog(BuildContext context) async {
    final c = context.arcana;
    var format = VaultImportFormat.chrome;
    final dataCtrl = TextEditingController();
    String? err;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text(
              'Import passwords locally',
              style: ArcanaTextStyles.sectionTitle(c.textPrimary),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<VaultImportFormat>(
                    initialValue: format,
                    decoration: const InputDecoration(labelText: 'Source format'),
                    items: VaultImportFormat.values
                        .map(
                          (f) => DropdownMenuItem<VaultImportFormat>(
                            value: f,
                            child: Text(f.label),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setDialogState(() => format = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: dataCtrl,
                    label: 'CSV / JSON path or content',
                    multiline: true,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Security reminder: Arcana parses exports strictly in memory and encrypts directly into SQLCipher. Permanently delete your plaintext CSV/JSON file afterward.',
                    style: ArcanaTextStyles.caption(c.warning),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(err!, style: ArcanaTextStyles.caption(c.danger)),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () async {
                  final rawInput = dataCtrl.text.trim();
                  if (rawInput.isEmpty) {
                    setDialogState(() {
                      err = 'Provide file path or exported text.';
                    });
                    return;
                  }
                  try {
                    var content = rawInput;
                    if (!rawInput.contains('\n') &&
                        !rawInput.startsWith('{') &&
                        !rawInput.contains(',')) {
                      final f = File(rawInput);
                      if (await f.exists()) {
                        content = await f.readAsString();
                      }
                    }
                    final res = controller.importThirdPartyBackup(
                      format: format,
                      rawContent: content,
                    );
                    if (!ctx.mounted) return;
                    Navigator.of(ctx).pop();
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Imported ${res.importedItems} item(s). Delete your unencrypted ${format.label} export file now.',
                        ),
                      ),
                    );
                  } catch (e) {
                    if (!ctx.mounted) return;
                    setDialogState(() => err = e.toString());
                  }
                },
                child: const Text('Import'),
              ),
            ],
          ),
        ),
      );
    } finally {
      dataCtrl.dispose();
    }
  }

  Future<void> _confirmDeleteLocalVault(BuildContext context) async {
    final c = context.arcana;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete local vault data?',
          style: ArcanaTextStyles.sectionTitle(c.textPrimary),
        ),
        content: Text(
          'This erases the local encrypted database, biometric keys, and autofill cache from this device. Cloud-synced vaults can still be restored by signing back in; local-only vaults cannot be recovered unless you have an .arcana backup.',
          style: ArcanaTextStyles.bodySmall(c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Delete local data',
              style: TextStyle(color: c.danger),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await controller.deleteLocalVaultData();
    if (!context.mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final themeLabel = switch (controller.themeMode) {
          ThemeMode.dark => 'Dark',
          ThemeMode.light => 'Light',
          ThemeMode.system => 'System',
        };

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
                        title: 'Settings',
                        subtitle: 'Your vault, security, and preferences.',
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: c.surface,
                              borderRadius:
                                  BorderRadius.circular(ArcanaRadii.card),
                              border: Border.all(color: c.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  controller.userFullName,
                                  style: ArcanaTextStyles.sectionTitle(
                                    c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  controller.userEmail,
                                  style: ArcanaTextStyles.bodySmall(
                                    c.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                StrongPasswordBanner(
                                  text:
                                      'Vault unlocked · ${controller.items.length} encrypted items',
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 24),
                          const ArcanaSectionEyebrow('PREFERENCES'),
                          const SizedBox(height: 12),
                          VaultItemRow(
                            icon: Icons.palette_outlined,
                            title: 'Appearance',
                            subtitle: themeLabel,
                            onTap: () => _showThemePicker(context),
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.password_rounded,
                            title: 'Change master password',
                            subtitle: 'Re-wraps Vault Key via Argon2id',
                            onTap: () => _showChangePasswordDialog(context),
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.verified_user_outlined,
                            title: 'Security center',
                            subtitle: 'Inspect weak or reused passwords',
                            onTap: onOpenSecurityCenter,
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.history_rounded,
                            title: 'All activity',
                            subtitle: 'View encrypted local audit log',
                            onTap: onOpenActivity,
                          ),
                          const SizedBox(height: 24),
                          const ArcanaSectionEyebrow('SECURITY'),
                          const SizedBox(height: 12),
                          VaultItemRow(
                            icon: Icons.fingerprint_rounded,
                            title: controller.biometricsAvailable
                                ? '${controller.biometricType.displayName} unlock'
                                : 'Biometric unlock',
                            subtitle: !controller.biometricsAvailable
                                ? 'Unavailable on this device'
                                : controller.biometricsEnabled
                                    ? 'Enabled · Hardware-wrapped Vault Key'
                                    : 'Tap to wrap Vault Key with biometrics',
                            trailing: ArcanaSwitch(
                              value: controller.biometricsEnabled,
                              onChanged: controller.biometricsAvailable &&
                                      !controller.isBusy
                                  ? (v) => _toggleBiometrics(context, v)
                                  : (_) {},
                            ),
                            onTap: controller.biometricsAvailable &&
                                    !controller.isBusy
                                ? () => _toggleBiometrics(
                                      context,
                                      !controller.biometricsEnabled,
                                    )
                                : null,
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.timer_outlined,
                            title: 'Auto-lock timeout',
                            subtitle: controller.autoLockTimeout.label,
                            onTap: () => _showAutoLockPicker(context),
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.content_paste_off_outlined,
                            title: 'Clipboard auto-clear',
                            subtitle:
                                'Clear copied secrets after ${controller.clipboardClearSeconds}s',
                            onTap: () => _showClipboardTimerPicker(context),
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.visibility_off_outlined,
                            title: 'Screen capture protection',
                            subtitle: controller.screenProtectionEnabled
                                ? 'Protected (FLAG_SECURE / private window)'
                                : 'Screenshots & app previews allowed',
                            trailing: ArcanaSwitch(
                              value: controller.screenProtectionEnabled,
                              onChanged: controller.setScreenProtectionEnabled,
                            ),
                            onTap: () => controller.setScreenProtectionEnabled(
                              !controller.screenProtectionEnabled,
                            ),
                          ),
                          const SizedBox(height: 24),
                          const ArcanaSectionEyebrow('CLOUD SYNC'),
                          const SizedBox(height: 12),
                          VaultItemRow(
                            icon: Icons.cloud_sync_outlined,
                            title: controller.isCloudLinked
                                ? 'Sync now'
                                : 'Connect Cloudflare sync',
                            subtitle: controller.isCloudLinked
                                ? controller.syncStatusLabel
                                : 'End-to-end encrypted macOS ↔ Android sync',
                            onTap: controller.isBusy
                                ? null
                                : () {
                                    if (controller.isCloudLinked) {
                                      controller.syncNow();
                                    } else {
                                      _showLinkCloudDialog(context);
                                    }
                                  },
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.dns_outlined,
                            title: 'Sync server URL',
                            subtitle: controller.cloudBaseUrl,
                            onTap: () => _showWorkerUrlDialog(context),
                          ),
                          if (controller.isCloudLinked) ...[
                            const SizedBox(height: 10),
                            VaultItemRow(
                              icon: Icons.devices_outlined,
                              title: 'Connected devices',
                              subtitle: controller.connectedDevices.isEmpty
                                  ? 'Manage active macOS & Android sessions'
                                  : '${controller.connectedDevices.length} active devices',
                              onTap: () => _showDevicesSheet(context),
                            ),
                          ],
                          const SizedBox(height: 24),
                          const ArcanaSectionEyebrow('BACKUP & PORTABILITY'),
                          const SizedBox(height: 12),
                          VaultItemRow(
                            icon: Icons.archive_outlined,
                            title: 'Export encrypted .arcana backup',
                            subtitle:
                                'Argon2id + XChaCha20-Poly1305 passphrase-locked archive',
                            onTap: () => _showExportArcanaDialog(context),
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.unarchive_outlined,
                            title: 'Restore from .arcana backup',
                            subtitle:
                                'Decrypt and merge items & folders locally',
                            onTap: () => _showImportArcanaDialog(context),
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.file_upload_outlined,
                            title: 'Import from password manager',
                            subtitle:
                                'Chrome CSV, Bitwarden CSV/JSON, 1Password CSV',
                            onTap: () => _showThirdPartyImportDialog(context),
                          ),
                          const SizedBox(height: 24),
                          const ArcanaSectionEyebrow('OS AUTOFILL'),
                          const SizedBox(height: 12),
                          VaultItemRow(
                            icon: Icons.auto_fix_high_outlined,
                            title: 'OS Autofill',
                            subtitle: controller.autofillEnabled
                                ? 'Encrypted login index synced to system'
                                : 'Fill logins in Safari, Chrome & apps',
                            trailing: ArcanaSwitch(
                              value: controller.autofillEnabled,
                              onChanged: controller.setAutofillEnabled,
                            ),
                            onTap: () => controller.setAutofillEnabled(
                              !controller.autofillEnabled,
                            ),
                          ),
                          const SizedBox(height: 10),
                          VaultItemRow(
                            icon: Icons.admin_panel_settings_outlined,
                            title: 'Set Arcana as System Autofill',
                            subtitle: controller.systemAutofillActive
                                ? 'Active system autofill provider'
                                : 'Open system settings to enable Arcana',
                            onTap: () async {
                              await controller.openSystemAutofillSettings();
                            },
                          ),
                          const SizedBox(height: 24),
                          ArcanaSecondaryButton(
                            label: 'Lock vault',
                            textColor: c.danger,
                            onPressed: () {
                              Navigator.of(context).popUntil((r) => r.isFirst);
                              controller.lockVault();
                            },
                          ),
                          const SizedBox(height: 12),
                          ArcanaSecondaryButton(
                            label: 'Log out / Delete local vault data',
                            textColor: c.danger,
                            onPressed: () => _confirmDeleteLocalVault(context),
                          ),
                          const ArcanaEncryptionFooter(),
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
