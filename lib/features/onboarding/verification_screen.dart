import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_logo.dart';

/// Matches Figma `04 · Arcana / Verification` (`1:493` Dark, `1:860` Light).
class VerificationScreen extends StatefulWidget {
  const VerificationScreen({
    super.key,
    required this.email,
    required this.onVerified,
    required this.onBack,
  });

  final String email;
  final ValueChanged<String> onVerified;
  final VoidCallback onBack;

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController(text: '246817');
  int _secondsRemaining = 28;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _emailCtrl.text = widget.email;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_secondsRemaining <= 0) {
        t.cancel();
      } else if (mounted) {
        setState(() => _secondsRemaining--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final digits = _codeCtrl.text.padRight(6, ' ').substring(0, 6).split('');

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
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: c.progressTrack,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: c.progressTrack,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                  Text(
                    'A little check.\nA lot of security.',
                    style: ArcanaTextStyles.displayHero(c.textPrimary),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Enter the 6-digit code sent to\n${_emailCtrl.text.isEmpty ? 'your email address' : _emailCtrl.text}',
                    style: ArcanaTextStyles.bodyMedium(c.textSecondary),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Email address',
                      labelStyle: ArcanaTextStyles.caption(c.textSecondary),
                      filled: true,
                      fillColor: c.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(ArcanaRadii.input),
                        borderSide: BorderSide(color: c.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(ArcanaRadii.input),
                        borderSide: BorderSide(color: c.border),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List<Widget>.generate(6, (i) {
                      return Container(
                        width: 52,
                        height: 64,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: c.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: digits[i].trim().isNotEmpty
                                ? c.accentText
                                : c.border,
                          ),
                        ),
                        child: Text(
                          digits[i].trim(),
                          style: ArcanaTextStyles.headerTitle(c.textPrimary),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _codeCtrl,
                    maxLength: 6,
                    keyboardType: TextInputType.number,
                    style: ArcanaTextStyles.bodySmall(c.textSecondary),
                    decoration: InputDecoration(
                      counterText: '',
                      hintText: 'Edit 6-digit code',
                      hintStyle: ArcanaTextStyles.caption(c.textMuted),
                      isDense: true,
                      border: InputBorder.none,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _secondsRemaining > 0
                        ? 'Didn’t get a code? Resend in 00:${_secondsRemaining.toString().padLeft(2, '0')}'
                        : 'Didn’t get a code? Resend code (local demo)',
                    style: ArcanaTextStyles.bodySmall(c.textSecondary),
                  ),
                  const SizedBox(height: 28),
                  ArcanaPrimaryButton(
                    label: 'Verify email  →',
                    onPressed: _emailCtrl.text.trim().contains('@') &&
                            _codeCtrl.text.trim().length == 6
                        ? () => widget.onVerified(_emailCtrl.text.trim())
                        : null,
                  ),
                  const SizedBox(height: 12),
                  ArcanaSecondaryButton(
                    label: 'Use a different email',
                    onPressed: () => _emailCtrl.clear(),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: Text(
                      'Local verification step · Cloud OTP activates in Phase 4.',
                      textAlign: TextAlign.center,
                      style: ArcanaTextStyles.caption(c.textSecondary),
                    ),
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
