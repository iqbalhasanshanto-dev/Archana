import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_inputs.dart';
import '../../shared/widgets/arcana_logo.dart';

/// Matches Figma `03 · Arcana / Authentication` (`1:522` Dark, `1:841` Light).
class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.controller,
    required this.onCreateAccount,
    this.onBack,
  });

  final VaultController controller;
  final VoidCallback onCreateAccount;
  final VoidCallback? onBack;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _serverUrlController = TextEditingController();
  bool _didAutoPromptBiometrics = false;
  bool _showServerField = false;

  @override
  void initState() {
    super.initState();
    _emailController.text = widget.controller.userEmail;
    _serverUrlController.text = widget.controller.cloudBaseUrl;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _didAutoPromptBiometrics) return;
      final c = widget.controller;
      if (c.autoPromptBiometrics &&
          c.hasExistingVault &&
          c.biometricsEnabled &&
          c.biometricsAvailable &&
          !c.isBusy) {
        _didAutoPromptBiometrics = true;
        _unlockWithBiometrics();
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _serverUrlController.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    final password = _passwordController.text;
    if (password.isEmpty) return;
    if (!widget.controller.hasExistingVault) {
      final email = _emailController.text.trim();
      if (email.isEmpty) return;
      await widget.controller.signInExistingCloudVault(
        email: email,
        masterPassword: password,
        baseUrl: _serverUrlController.text.trim(),
      );
      return;
    }
    await widget.controller.unlockWithPassword(password);
  }

  Future<void> _unlockWithBiometrics() async {
    await widget.controller.unlockWithBiometrics();
  }

  Future<void> _showRecoveryDialog() async {
    final rkCtrl = TextEditingController();
    final newPwCtrl = TextEditingController();
    final c = context.arcana;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Recover vault',
          style: ArcanaTextStyles.sectionTitle(c.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Enter your 52-character Base32 recovery key and choose a new master password.',
              style: ArcanaTextStyles.caption(c.textSecondary),
            ),
            const SizedBox(height: 14),
            ArcanaTextField(
              controller: rkCtrl,
              label: 'Recovery key',
              hintText: 'ABCD-EFGH-...',
            ),
            const SizedBox(height: 12),
            ArcanaTextField(
              controller: newPwCtrl,
              label: 'New master password',
              hintText: 'At least 12 characters',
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
              final ok = await widget.controller.recoverWithRecoveryKey(
                recoveryKeyText: rkCtrl.text,
                newMasterPassword: newPwCtrl.text,
              );
              if (ok && ctx.mounted) Navigator.pop(ctx);
            },
            style: FilledButton.styleFrom(backgroundColor: c.accent),
            child: Text('Recover', style: TextStyle(color: c.onAccent)),
          ),
        ],
      ),
    );
    rkCtrl.dispose();
    newPwCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final hasVault = widget.controller.hasExistingVault;
        final err = widget.controller.lastError;
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: ArcanaResponsive.mobileMaxContentWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                      child: Row(
                        children: [
                          if (widget.onBack != null)
                            ArcanaBackButton(size: 44, onPressed: widget.onBack)
                          else
                            const SizedBox(width: 44),
                          const Spacer(),
                          const ArcanaLogoMark(size: 44),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                      child: Text(
                        'Welcome\nback to\nyour vault.',
                        style: ArcanaTextStyles.displayHero(c.textPrimary),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(ArcanaRadii.deviceFrame),
                          ),
                          border: Border(top: BorderSide(color: c.border)),
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                hasVault
                                    ? 'Unlock Arcana'
                                    : 'Sign in to Arcana',
                                style: ArcanaTextStyles.headerTitle(
                                  c.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Your secrets are safe here.',
                                style: ArcanaTextStyles.bodySmall(
                                  c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 20),
                              ArcanaTextField(
                                controller: _emailController,
                                label: 'Email address',
                                hintText: 'adam.james@email.com',
                                readOnly: hasVault,
                                keyboardType: TextInputType.emailAddress,
                              ),
                              const SizedBox(height: 16),
                              ArcanaTextField(
                                controller: _passwordController,
                                label: 'Master password',
                                hintText: 'Enter master password',
                                obscureText: true,
                                showVisibilityToggle: true,
                                errorText: err,
                                onSubmitted: (_) => _unlock(),
                              ),
                              if (!hasVault) ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                    onPressed: () => setState(
                                      () =>
                                          _showServerField = !_showServerField,
                                    ),
                                    child: Text(
                                      _showServerField
                                          ? 'Hide sync server URL'
                                          : 'Custom sync server URL',
                                      style: ArcanaTextStyles.caption(
                                        c.accentText,
                                      ),
                                    ),
                                  ),
                                ),
                                if (_showServerField) ...[
                                  ArcanaTextField(
                                    controller: _serverUrlController,
                                    label: 'Cloudflare Worker URL',
                                    hintText: 'https://arcana-sync.workers.dev',
                                    keyboardType: TextInputType.url,
                                  ),
                                  const SizedBox(height: 8),
                                ],
                              ] else ...[
                                const SizedBox(height: 8),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: _showRecoveryDialog,
                                    child: Text(
                                      'Forgot password?',
                                      style: ArcanaTextStyles.bodySmall(
                                        c.accentText,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              ArcanaPrimaryButton(
                                label: hasVault
                                    ? 'Unlock vault  →'
                                    : 'Sign in & sync vault  →',
                                isLoading: widget.controller.isBusy,
                                onPressed: _unlock,
                              ),
                              const SizedBox(height: 12),
                              ArcanaSecondaryButton(
                                label: switch ((
                                  hasVault,
                                  widget.controller.biometricsAvailable,
                                  widget.controller.biometricsEnabled,
                                )) {
                                  (true, true, true) =>
                                    'Unlock with ${widget.controller.biometricType.displayName}',
                                  (true, true, false) =>
                                    'Enable ${widget.controller.biometricType.displayName} in Settings',
                                  _ => 'Biometric unlock unavailable',
                                },
                                onPressed: (hasVault &&
                                        widget.controller.biometricsAvailable &&
                                        widget.controller.biometricsEnabled &&
                                        !widget.controller.isBusy)
                                    ? _unlockWithBiometrics
                                    : null,
                              ),
                              const SizedBox(height: 14),
                              Center(
                                child: TextButton(
                                  onPressed: widget.onCreateAccount,
                                  child: Text(
                                    'New to Arcana? Create an account',
                                    style: ArcanaTextStyles.bodySmall(
                                      c.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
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
      },
    );
  }
}
