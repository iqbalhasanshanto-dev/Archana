import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/platform/auto_lock_manager.dart';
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
                          const ArcanaSectionEyebrow('UPCOMING'),
                          const SizedBox(height: 12),
                          const VaultItemRow(
                            icon: Icons.auto_fix_high_outlined,
                            title: 'OS Autofill',
                            subtitle:
                                'macOS & Android Autofill activates in Phase 6',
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
