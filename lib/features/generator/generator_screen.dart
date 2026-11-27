import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../core/crypto/password_gen.dart';
import '../../core/platform/clipboard_guard.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';

/// Matches Figma `21 · Arcana / Password generator` (`1:598` Dark, `1:1292` Light).
class GeneratorScreen extends StatefulWidget {
  const GeneratorScreen({
    super.key,
    required this.generator,
    this.selectionMode = false,
    this.onOpenSettings,
    this.clipboardGuard,
    this.clipboardClearSeconds = 30,
  });

  final PasswordGenerator generator;
  final bool selectionMode;
  final VoidCallback? onOpenSettings;
  final ClipboardGuard? clipboardGuard;
  final int clipboardClearSeconds;

  @override
  State<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends State<GeneratorScreen> {
  bool _passphraseMode = false;
  int _length = 20;
  bool _upperLower = true;
  bool _numbers = true;
  bool _symbols = true;
  bool _excludeAmbiguous = false;

  int _wordCount = 5;
  bool _capitalizeWords = true;
  bool _includeWordDigit = true;

  late String _current;
  ClipboardGuard? _localGuard;

  ClipboardGuard get _effectiveGuard =>
      widget.clipboardGuard ?? (_localGuard ??= ClipboardGuard());

  @override
  void initState() {
    super.initState();
    _regenerate();
  }

  @override
  void dispose() {
    _localGuard?.dispose();
    super.dispose();
  }

  void _regenerate() {
    if (_passphraseMode) {
      _current = widget.generator.generatePassphrase(
        PassphraseOptions(
          wordCount: _wordCount,
          separator: '-',
          capitalize: _capitalizeWords,
          includeNumber: _includeWordDigit,
        ),
      );
    } else {
      // Ensure at least one character set stays enabled
      final anyEnabled = _upperLower || _numbers || _symbols;
      _current = widget.generator.generatePassword(
        PasswordOptions(
          length: _length,
          includeUppercase: anyEnabled ? _upperLower : true,
          includeLowercase: anyEnabled ? _upperLower : true,
          includeDigits: _numbers,
          includeSymbols: _symbols,
          excludeAmbiguous: _excludeAmbiguous,
        ),
      );
    }
  }

  Future<void> _copyCurrent() async {
    await _effectiveGuard.copySecret(
      label: _passphraseMode ? 'Passphrase' : 'Generated password',
      secret: _current,
      ttlSeconds: widget.clipboardClearSeconds,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Copied securely · auto-clears in ${widget.clipboardClearSeconds}s',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final strength = widget.generator.evaluateStrength(_current);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: ArcanaResponsive.mobileMaxContentWidth,
        ),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 120),
          children: [
            if (widget.selectionMode)
              const ArcanaHeader(
                title: 'Generator',
                subtitle: 'Strong passwords. One less thing to worry about.',
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Generator',
                          style: ArcanaTextStyles.pageTitle(c.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Strong passwords. One less thing to worry about.',
                          style: ArcanaTextStyles.bodySmall(c.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onOpenSettings != null)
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
            ],
            Row(
              children: [
                _ModeChip(
                  label: 'Password',
                  selected: !_passphraseMode,
                  onTap: () => setState(() {
                    _passphraseMode = false;
                    _regenerate();
                  }),
                ),
                const SizedBox(width: 8),
                _ModeChip(
                  label: 'Passphrase',
                  selected: _passphraseMode,
                  onTap: () => setState(() {
                    _passphraseMode = true;
                    _regenerate();
                  }),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(ArcanaRadii.card),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _passphraseMode
                        ? 'YOUR NEW PASSPHRASE'
                        : 'YOUR NEW PASSWORD',
                    style: ArcanaTextStyles.eyebrow(c.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  SelectableText(
                    _current,
                    style: TextStyle(
                      fontFamily: ArcanaTextStyles.primaryFont,
                      fontSize: _passphraseMode ? 20 : 22,
                      fontWeight: FontWeight.w500,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: (strength.score / 100).clamp(0.0, 1.0),
                      minHeight: 4,
                      backgroundColor: c.progressTrack,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        strength.strength == PasswordStrength.weak
                            ? c.warning
                            : c.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    strength.label,
                    style: ArcanaTextStyles.eyebrow(
                      strength.strength == PasswordStrength.weak
                          ? c.warning
                          : c.accentText,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ArcanaPrimaryButton(
                    label: widget.selectionMode
                        ? 'Use this password'
                        : 'Copy password',
                    height: ArcanaSpacing.secondaryCtaHeight,
                    onPressed: widget.selectionMode
                        ? () => Navigator.of(context).pop(_current)
                        : _copyCurrent,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: TextButton(
                onPressed: () => setState(_regenerate),
                child: Text(
                  '↻  Generate another',
                  style: ArcanaTextStyles.bodyMedium(c.accentText),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: c.surface,
                borderRadius: BorderRadius.circular(ArcanaRadii.card),
                border: Border.all(color: c.border),
              ),
              child: _passphraseMode
                  ? _buildPassphraseControls(c)
                  : _buildPasswordControls(c),
            ),
            if (widget.selectionMode) ...[
              const SizedBox(height: 16),
              ArcanaSecondaryButton(
                label: 'Copy to clipboard instead',
                onPressed: _copyCurrent,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPasswordControls(ArcanaColors c) {
    return Column(
      children: [
        Row(
          children: [
            Text(
              'Password length',
              style: ArcanaTextStyles.bodyMedium(c.textPrimary),
            ),
            const Spacer(),
            Text(
              '$_length',
              style: ArcanaTextStyles.bodyMedium(c.accentText),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: c.accent,
            inactiveTrackColor: c.progressTrack,
            thumbColor: c.accentText,
            overlayColor: c.accent.withValues(alpha: 0.2),
            trackHeight: 4,
          ),
          child: Slider(
            min: 8,
            max: 64,
            divisions: 56,
            value: _length.toDouble(),
            onChanged: (v) => setState(() {
              _length = v.round();
              _regenerate();
            }),
          ),
        ),
        const SizedBox(height: 8),
        _ControlSwitchRow(
          label: 'Uppercase & lowercase',
          value: _upperLower,
          onChanged: (v) {
            if (!v && !_numbers && !_symbols) return;
            setState(() {
              _upperLower = v;
              _regenerate();
            });
          },
        ),
        const SizedBox(height: 16),
        _ControlSwitchRow(
          label: 'Numbers',
          value: _numbers,
          onChanged: (v) {
            if (!_upperLower && !v && !_symbols) return;
            setState(() {
              _numbers = v;
              _regenerate();
            });
          },
        ),
        const SizedBox(height: 16),
        _ControlSwitchRow(
          label: 'Symbols',
          value: _symbols,
          onChanged: (v) {
            if (!_upperLower && !_numbers && !v) return;
            setState(() {
              _symbols = v;
              _regenerate();
            });
          },
        ),
        const SizedBox(height: 16),
        _ControlSwitchRow(
          label: 'Exclude ambiguous (0, O, l, 1)',
          value: _excludeAmbiguous,
          onChanged: (v) => setState(() {
            _excludeAmbiguous = v;
            _regenerate();
          }),
        ),
      ],
    );
  }

  Widget _buildPassphraseControls(ArcanaColors c) {
    return Column(
      children: [
        Row(
          children: [
            Text(
              'Word count',
              style: ArcanaTextStyles.bodyMedium(c.textPrimary),
            ),
            const Spacer(),
            Text(
              '$_wordCount',
              style: ArcanaTextStyles.bodyMedium(c.accentText),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: c.accent,
            inactiveTrackColor: c.progressTrack,
            thumbColor: c.accentText,
            trackHeight: 4,
          ),
          child: Slider(
            min: 3,
            max: 12,
            divisions: 9,
            value: _wordCount.toDouble(),
            onChanged: (v) => setState(() {
              _wordCount = v.round();
              _regenerate();
            }),
          ),
        ),
        const SizedBox(height: 8),
        _ControlSwitchRow(
          label: 'Capitalize words',
          value: _capitalizeWords,
          onChanged: (v) => setState(() {
            _capitalizeWords = v;
            _regenerate();
          }),
        ),
        const SizedBox(height: 16),
        _ControlSwitchRow(
          label: 'Include number',
          value: _includeWordDigit,
          onChanged: (v) => setState(() {
            _includeWordDigit = v;
            _regenerate();
          }),
        ),
      ],
    );
  }
}

class _ControlSwitchRow extends StatelessWidget {
  const _ControlSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: ArcanaTextStyles.bodyMedium(context.arcana.textPrimary),
          ),
        ),
        ArcanaSwitch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
