import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/crypto/password_gen.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_inputs.dart';
import '../../shared/widgets/arcana_logo.dart';

/// Matches Figma `05 · Arcana / Personal details` (`1:469` Dark, `1:889` Light)
/// plus the mandatory one-time `RecoveryKey` offline backup confirmation.
class PersonalDetailsScreen extends StatefulWidget {
  const PersonalDetailsScreen({
    super.key,
    required this.controller,
    required this.verifiedEmail,
    required this.onCompleted,
    required this.onBack,
  });

  final VaultController controller;
  final String verifiedEmail;
  final VoidCallback onCompleted;
  final VoidCallback onBack;

  @override
  State<PersonalDetailsScreen> createState() => _PersonalDetailsScreenState();
}

class _PersonalDetailsScreenState extends State<PersonalDetailsScreen> {
  final _nameCtrl = TextEditingController();
  final _pwCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  String? _nameError;
  String? _pwError;
  String? _confirmError;
  String? _generatedRecoveryKey;
  bool _confirmedBackup = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pwCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameCtrl.text.trim();
    final pw = _pwCtrl.text;
    final confirm = _confirmCtrl.text;

    setState(() {
      _nameError = name.isEmpty ? 'Full name is required.' : null;
      _pwError = pw.length < 12
          ? 'Master password must be at least 12 characters.'
          : null;
      _confirmError = pw != confirm ? 'Passwords do not match.' : null;
    });

    if (_nameError != null || _pwError != null || _confirmError != null) {
      return;
    }

    final rk = await widget.controller.createVault(
      fullName: name,
      email: widget.verifiedEmail,
      masterPassword: pw,
      autoUnlock: false,
    );
    if (!mounted) return;
    setState(() => _generatedRecoveryKey = rk);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final strength =
        widget.controller.passwordGenerator.evaluateStrength(_pwCtrl.text);

    if (_generatedRecoveryKey != null) {
      return _RecoveryKeyBackupView(
        recoveryKey: _generatedRecoveryKey!,
        confirmed: _confirmedBackup,
        onToggleConfirmed: (v) => setState(() => _confirmedBackup = v),
        onCopyRecoveryKey: () => widget.controller.copySecret(
          label: 'Recovery key',
          secret: _generatedRecoveryKey!,
        ),
        clipboardClearSeconds: widget.controller.clipboardClearSeconds,
        onContinue: widget.onCompleted,
      );
    }

    final progressColor = switch (strength.strength) {
      PasswordStrength.weak => c.warning,
      PasswordStrength.fair => c.warning,
      PasswordStrength.strong || PasswordStrength.veryStrong => c.accent,
    };

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ArcanaBackButton(size: 44, onPressed: widget.onBack),
                      const Spacer(),
                      const ArcanaLogoMark(size: 44),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const ArcanaSectionEyebrow('SET UP YOUR VAULT'),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Container(height: 3, color: c.accent),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Container(height: 3, color: c.accent),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Container(height: 3, color: c.progressTrack),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Make it\nyours.',
                    style: ArcanaTextStyles.displayHero(c.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Set up your profile and the one password that protects your entire vault.',
                    style: ArcanaTextStyles.bodyMedium(c.textSecondary),
                  ),
                  const SizedBox(height: 24),
                  ArcanaTextField(
                    controller: _nameCtrl,
                    label: 'Full name',
                    hintText: 'Adam James',
                    errorText: _nameError,
                  ),
                  const SizedBox(height: 16),
                  ArcanaTextField(
                    controller: _pwCtrl,
                    label: 'Master password',
                    hintText: 'Use at least 12 characters',
                    obscureText: true,
                    showVisibilityToggle: true,
                    errorText: _pwError,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: (strength.score / 100).clamp(0.0, 1.0),
                      minHeight: 3,
                      backgroundColor: c.progressTrack,
                      valueColor: AlwaysStoppedAnimation<Color>(progressColor),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _pwCtrl.text.isEmpty
                        ? 'Strong · use at least 12 characters'
                        : '${strength.label} · ${strength.entropyBits.round()} bits entropy',
                    style: ArcanaTextStyles.caption(
                      _pwCtrl.text.isEmpty ? c.textSecondary : progressColor,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ArcanaTextField(
                    controller: _confirmCtrl,
                    label: 'Confirm master password',
                    hintText: 'Re-enter master password',
                    obscureText: true,
                    showVisibilityToggle: true,
                    errorText: _confirmError,
                  ),
                  const SizedBox(height: 28),
                  ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) => ArcanaPrimaryButton(
                      label: 'Continue  →',
                      isLoading: widget.controller.isBusy,
                      onPressed: _submit,
                    ),
                  ),
                  const ArcanaEncryptionFooter(
                    text: 'Your master password is never stored by Arcana.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RecoveryKeyBackupView extends StatelessWidget {
  const _RecoveryKeyBackupView({
    required this.recoveryKey,
    required this.confirmed,
    required this.onToggleConfirmed,
    required this.onCopyRecoveryKey,
    required this.clipboardClearSeconds,
    required this.onContinue,
  });

  final String recoveryKey;
  final bool confirmed;
  final ValueChanged<bool> onToggleConfirmed;
  final Future<void> Function() onCopyRecoveryKey;
  final int clipboardClearSeconds;
  final VoidCallback onContinue;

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
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ArcanaSectionEyebrow('OFFLINE RECOVERY KEY'),
                  const SizedBox(height: 12),
                  Text(
                    'Save your\nrecovery key.',
                    style: ArcanaTextStyles.displayHero(c.textPrimary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Because Arcana is zero-knowledge, this 52-character key is the only way to recover your vault if you forget your master password.',
                    style: ArcanaTextStyles.bodyMedium(c.textSecondary),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(ArcanaRadii.card),
                      border: Border.all(color: c.borderStrong),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          recoveryKey,
                          style: TextStyle(
                            fontFamily: ArcanaTextStyles.primaryFont,
                            fontSize: 15,
                            height: 1.55,
                            fontWeight: FontWeight.w500,
                            color: c.accentText,
                          ),
                        ),
                        const SizedBox(height: 14),
                        ArcanaSecondaryButton(
                          label: 'Copy recovery key',
                          height: 44,
                          onPressed: () async {
                            await onCopyRecoveryKey();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Recovery key copied · auto-clears in ${clipboardClearSeconds}s',
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  CheckboxListTile(
                    value: confirmed,
                    onChanged: (v) => onToggleConfirmed(v ?? false),
                    activeColor: c.accent,
                    checkColor: c.onAccent,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'I have saved my recovery key in a safe offline place.',
                      style: ArcanaTextStyles.bodySmall(c.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ArcanaPrimaryButton(
                    label: 'Continue  →',
                    onPressed: confirmed ? onContinue : null,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
