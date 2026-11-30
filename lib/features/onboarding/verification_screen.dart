import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/network/api_client.dart';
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
    this.controller,
  });

  final String email;
  final ValueChanged<String> onVerified;
  final VoidCallback onBack;
  final VaultController? controller;

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  final _emailCtrl = TextEditingController();
  late final List<TextEditingController> _digitCtrls =
      List<TextEditingController>.generate(6, (_) => TextEditingController());
  late final List<FocusNode> _digitFocus =
      List<FocusNode>.generate(6, (_) => FocusNode());

  Timer? _timer;
  int _secondsRemaining = 0;
  bool _sendingOtp = false;
  bool _verifyingOtp = false;
  bool _otpSent = false;
  String? _statusMessage;
  bool _statusIsError = false;
  SyncApiClient? _fallbackApiClient;

  @override
  void initState() {
    super.initState();
    _emailCtrl.text = widget.email;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _emailCtrl.dispose();
    for (final ctrl in _digitCtrls) {
      ctrl.dispose();
    }
    for (final node in _digitFocus) {
      node.dispose();
    }
    _fallbackApiClient?.dispose();
    super.dispose();
  }

  String get _enteredCode => _digitCtrls.map((c) => c.text.trim()).join();

  bool get _hasValidEmail {
    final trimmed = _emailCtrl.text.trim();
    return trimmed.contains('@') && trimmed.contains('.');
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _secondsRemaining = 30);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _secondsRemaining <= 0) {
        t.cancel();
        return;
      }
      setState(() => _secondsRemaining--);
    });
  }

  Future<SendOtpResult> _dispatchSendOtp(String email) {
    final ctrl = widget.controller;
    if (ctrl != null) {
      return ctrl.sendVerificationOtp(email);
    }
    _fallbackApiClient ??= SyncApiClient();
    return _fallbackApiClient!.sendOtp(
      baseUrl: SyncApiClient.defaultBaseUrl,
      email: email,
    );
  }

  Future<bool> _dispatchVerifyOtp(String email, String code) {
    final ctrl = widget.controller;
    if (ctrl != null) {
      return ctrl.verifyEmailOtp(email, code);
    }
    _fallbackApiClient ??= SyncApiClient();
    return _fallbackApiClient!.verifyOtp(
      baseUrl: SyncApiClient.defaultBaseUrl,
      email: email,
      code: code,
    );
  }

  Future<void> _sendCode() async {
    final email = _emailCtrl.text.trim();
    if (!_hasValidEmail || _sendingOtp || _secondsRemaining > 0) return;

    setState(() {
      _sendingOtp = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      await _dispatchSendOtp(email);
      if (!mounted) return;
      _startCooldown();
      setState(() {
        _otpSent = true;
        _statusMessage = '6-digit verification code sent to $email.';
        _statusIsError = false;
      });
      _digitFocus.first.requestFocus();
    } on ApiException catch (e) {
      if (!mounted) return;
      final friendly = switch (e.code) {
        'OTP_EMAIL_NOT_CONFIGURED' =>
          'Email delivery is not configured on this server. Use "Skip email verification" below for a local/personal vault.',
        _ when e.isNetworkError =>
          'Unable to reach sync server right now. You can skip verification below for a local/personal vault.',
        _ => e.message,
      };
      setState(() {
        _statusMessage = friendly;
        _statusIsError = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'Failed to request code: $e';
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _sendingOtp = false);
      }
    }
  }

  Future<void> _verifyCode() async {
    final email = _emailCtrl.text.trim();
    final code = _enteredCode;
    if (!_hasValidEmail || code.length != 6 || _verifyingOtp) return;

    setState(() {
      _verifyingOtp = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    try {
      final verified = await _dispatchVerifyOtp(email, code);
      if (!mounted) return;
      if (verified) {
        widget.onVerified(email);
      } else {
        setState(() {
          _statusMessage = 'Incorrect verification code.';
          _statusIsError = true;
        });
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = e.isNetworkError
          ? 'Sync server unreachable. Skip email verification below to create a local/personal vault.'
          : e.message;
      setState(() {
        _statusMessage = msg;
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _verifyingOtp = false);
      }
    }
  }

  void _skipVerification() {
    final typed = _emailCtrl.text.trim();
    final resolvedEmail = typed.contains('@') ? typed : 'local@arcana.app';
    widget.onVerified(resolvedEmail);
  }

  void _onDigitChanged(int index, String raw) {
    final digitsOnly = raw.replaceAll(RegExp(r'\D'), '');
    if (digitsOnly.isEmpty) {
      _digitCtrls[index].text = '';
      setState(() {
        _statusMessage = null;
      });
      return;
    }

    if (digitsOnly.length > 1) {
      // Handle pasted or autofilled multi-digit strings cleanly across boxes.
      for (var offset = 0;
          offset < digitsOnly.length && (index + offset) < 6;
          offset++) {
        _digitCtrls[index + offset].text = digitsOnly[offset];
      }
      final nextIdx = (index + digitsOnly.length).clamp(0, 5);
      if (index + digitsOnly.length >= 6) {
        _digitFocus[5].unfocus();
      } else {
        _digitFocus[nextIdx].requestFocus();
      }
      setState(() => _statusMessage = null);
      return;
    }

    _digitCtrls[index].value = TextEditingValue(
      text: digitsOnly,
      selection: const TextSelection.collapsed(offset: 1),
    );
    if (index < 5) {
      _digitFocus[index + 1].requestFocus();
    } else {
      _digitFocus[index].unfocus();
    }
    setState(() => _statusMessage = null);
  }

  KeyEventResult _handleDigitKey(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _digitCtrls[index].text.isEmpty &&
        index > 0) {
      _digitCtrls[index - 1].clear();
      _digitFocus[index - 1].requestFocus();
      setState(() {});
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final codeComplete = _enteredCode.length == 6;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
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
                  const SizedBox(height: 12),
                  const ArcanaSectionEyebrow('SET UP YOUR VAULT'),
                  const SizedBox(height: 10),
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
                  const SizedBox(height: 18),
                  Text(
                    'A little check.\nA lot of security.',
                    style: ArcanaTextStyles.displayHero(c.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _otpSent
                        ? 'Enter the 6-digit code sent to\n${_emailCtrl.text.trim()}'
                        : 'Enter your email address to receive a 6-digit verification code.',
                    style: ArcanaTextStyles.bodyMedium(c.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _emailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    style: ArcanaTextStyles.bodyMedium(c.textPrimary),
                    decoration: InputDecoration(
                      labelText: 'Email address',
                      hintText: 'adam.james@email.com',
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
                  const SizedBox(height: 10),
                  ArcanaSecondaryButton(
                    height: 46,
                    label: _sendingOtp
                        ? 'Sending code…'
                        : (_secondsRemaining > 0
                            ? 'Code sent (${_secondsRemaining}s)'
                            : 'Send code'),
                    onPressed: (_hasValidEmail &&
                            !_sendingOtp &&
                            _secondsRemaining == 0)
                        ? _sendCode
                        : null,
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: List<Widget>.generate(6, (i) {
                      final hasDigit = _digitCtrls[i].text.isNotEmpty;
                      final isFocused = _digitFocus[i].hasFocus;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(right: i == 5 ? 0 : 8),
                          child: Focus(
                            onKeyEvent: (_, ev) => _handleDigitKey(i, ev),
                            child: GestureDetector(
                              onTap: () => _digitFocus[i].requestFocus(),
                              child: Container(
                                height: 60,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: c.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: (isFocused || hasDigit)
                                        ? c.accentText
                                        : c.border,
                                    width: isFocused ? 1.6 : 1,
                                  ),
                                ),
                                child: TextField(
                                  key: ValueKey<String>('otp_box_$i'),
                                  controller: _digitCtrls[i],
                                  focusNode: _digitFocus[i],
                                  textAlign: TextAlign.center,
                                  keyboardType: TextInputType.number,
                                  textInputAction: i == 5
                                      ? TextInputAction.done
                                      : TextInputAction.next,
                                  inputFormatters: <TextInputFormatter>[
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  style:
                                      ArcanaTextStyles.headerTitle(c.textPrimary),
                                  decoration: const InputDecoration(
                                    counterText: '',
                                    border: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                    isDense: true,
                                  ),
                                  onChanged: (v) => _onDigitChanged(i, v),
                                  onSubmitted: (_) {
                                    if (codeComplete && _hasValidEmail) {
                                      _verifyCode();
                                    }
                                  },
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Didn’t get a code? ',
                        style: ArcanaTextStyles.bodySmall(c.textSecondary),
                      ),
                      if (_secondsRemaining > 0)
                        Text(
                          'Resend in 00:${_secondsRemaining.toString().padLeft(2, '0')}',
                          style: ArcanaTextStyles.bodySmall(c.textMuted),
                        )
                      else
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed:
                              (_hasValidEmail && !_sendingOtp) ? _sendCode : null,
                          child: Text(
                            'Resend code',
                            style: ArcanaTextStyles.bodySmall(
                              (_hasValidEmail && !_sendingOtp)
                                  ? c.accentText
                                  : c.textMuted,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _statusMessage!,
                      style: ArcanaTextStyles.caption(
                        _statusIsError ? c.warning : c.accentText,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  ArcanaPrimaryButton(
                    label: 'Verify email  →',
                    isLoading: _verifyingOtp,
                    onPressed: (_hasValidEmail && codeComplete && !_verifyingOtp)
                        ? _verifyCode
                        : null,
                  ),
                  const SizedBox(height: 12),
                  ArcanaSecondaryButton(
                    label: 'Skip email verification (local/personal vault)',
                    onPressed: _skipVerification,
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
