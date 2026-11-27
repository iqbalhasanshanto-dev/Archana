import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/crypto/password_gen.dart';
import '../../core/crypto/totp.dart';
import '../../core/storage/vault_models.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';

/// Displays decrypted Login (`22`), Card (`38`), Identity, or Secure Note details.
class ItemDetailScreen extends StatefulWidget {
  const ItemDetailScreen({
    super.key,
    required this.controller,
    required this.item,
    required this.onEdit,
    this.embedded = false,
  });

  final VaultController controller;
  final VaultItem item;
  final VoidCallback onEdit;
  final bool embedded;

  @override
  State<ItemDetailScreen> createState() => _ItemDetailScreenState();
}

class _ItemDetailScreenState extends State<ItemDetailScreen> {
  bool _revealSecret = false;
  bool _revealCardNumber = false;
  bool _revealCvv = false;

  Future<void> _copy(String label, String value) async {
    await widget.controller.copySecret(
      label: label,
      secret: value,
      item: widget.item,
    );
    if (!mounted) return;
    final ttl = widget.controller.clipboardClearSeconds;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$label copied · auto-clears in ${ttl}s',
        ),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final c = context.arcana;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Delete ${widget.item.name}?',
          style: ArcanaTextStyles.sectionTitle(c.textPrimary),
        ),
        content: Text(
          'This item will be removed from your vault and marked as deleted across synced devices.',
          style: ArcanaTextStyles.bodySmall(c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: c.danger),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.deleteItem(widget.item);
      if (mounted && !widget.embedded) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final folderName = widget.controller.folders
            .where((f) => f.id == widget.item.folderId)
            .map((f) => f.name)
            .firstOrNull ??
        'Personal vault';

    final body = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: ArcanaResponsive.mobileMaxContentWidth,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ArcanaHeader(
                title: switch (widget.item) {
                  LoginItem() => 'Login details',
                  CardItem() => widget.item.name,
                  IdentityItem() => widget.item.name,
                  SecureNoteItem() => widget.item.name,
                },
                subtitle: widget.item is CardItem ? '$folderName / Cards' : null,
                showBack: !widget.embedded,
                trailing: TextButton(
                  onPressed: widget.onEdit,
                  child: Text(
                    'Edit',
                    style: ArcanaTextStyles.bodyMedium(c.accentText),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
                children: [
                  ListenableBuilder(
                    listenable: widget.controller.clipboardGuard,
                    builder: (context, _) {
                      final status = widget.controller.clipboardGuard.status;
                      if (status == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: c.surfaceMuted,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.timer_outlined,
                                size: 15,
                                color: c.accentText,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${status.label} copied · clears in ${status.remainingSeconds}s',
                                  style: ArcanaTextStyles.caption(c.accentText),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              TextButton(
                                onPressed: () => widget.controller.clipboardGuard
                                    .clearIfUnchanged(),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: Text(
                                  'Clear',
                                  style:
                                      ArcanaTextStyles.caption(c.textPrimary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  ...switch (widget.item) {
                    final LoginItem login =>
                      _buildLoginDetails(c, login, folderName),
                    final CardItem card =>
                      _buildCardDetails(c, card, folderName),
                    final IdentityItem id =>
                      _buildIdentityDetails(c, id, folderName),
                    final SecureNoteItem note =>
                      _buildNoteDetails(c, note, folderName),
                  },
                  if (widget.item.customFields.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const ArcanaSectionEyebrow('CUSTOM FIELDS'),
                    const SizedBox(height: 10),
                    for (final field in widget.item.customFields) ...[
                      _DetailFieldTile(
                        label: field.name,
                        value: field.type == CustomFieldType.hidden
                            ? '••••••••'
                            : field.value,
                        onCopy: () => _copy(field.name, field.value),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  const SizedBox(height: 24),
                  ArcanaSecondaryButton(
                    label: 'Delete item',
                    textColor: c.danger,
                    onPressed: _confirmDelete,
                  ),
                  const ArcanaEncryptionFooter(),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.embedded) return body;
    return Scaffold(body: SafeArea(child: body));
  }

  List<Widget> _buildLoginDetails(
    ArcanaColors c,
    LoginItem login,
    String folderName,
  ) {
    final strength =
        widget.controller.passwordGenerator.evaluateStrength(login.password);
    return [
      Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: c.iconTileBg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(Icons.vpn_key_outlined, size: 28, color: c.accentText),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(login.name, style: ArcanaTextStyles.headerTitle(c.textPrimary)),
                Text(folderName, style: ArcanaTextStyles.caption(c.textSecondary)),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      StrongPasswordBanner(
        text: '${strength.label} password · ${login.password.length} characters',
        isWarning: strength.strength == PasswordStrength.weak,
      ),
      const SizedBox(height: 18),
      if (login.urls.isNotEmpty) ...[
        _DetailFieldTile(
          label: 'Website',
          value: login.urls.first,
          onCopy: () => _copy('Website', login.urls.first),
        ),
        const SizedBox(height: 10),
      ],
      _DetailFieldTile(
        label: 'Email or username',
        value: login.username,
        onCopy: () => _copy('Username', login.username),
      ),
      const SizedBox(height: 10),
      _DetailFieldTile(
        label: 'Password',
        value: _revealSecret ? login.password : '••••••••••••••••',
        trailingExtra: IconButton(
          icon: Icon(
            _revealSecret
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            size: 19,
            color: c.textSecondary,
          ),
          onPressed: () => setState(() => _revealSecret = !_revealSecret),
        ),
        onCopy: () => _copy('Password', login.password),
      ),
      const SizedBox(height: 10),
      if (login.totpSecret?.trim().isNotEmpty == true)
        _LiveTotpTile(
          rawSecret: login.totpSecret!,
          onCopyCode: (code) => _copy('Two-factor code', code),
        )
      else
        const _DetailFieldTile(
          label: 'Two-factor authentication',
          value: 'Not configured',
        ),
      if (login.notes?.isNotEmpty == true) ...[
        const SizedBox(height: 10),
        _DetailFieldTile(label: 'Notes', value: login.notes!),
      ],
    ];
  }

  List<Widget> _buildCardDetails(
    ArcanaColors c,
    CardItem card,
    String folderName,
  ) {
    return [
      PaymentCardPreview(
        cardName: card.name,
        brand: card.brand ?? 'Card',
        cardNumber: card.cardNumber,
        cardholderName: card.cardholderName,
        expiry: '${card.expiryMonth} / ${card.expiryYear}',
        revealNumber: _revealCardNumber,
      ),
      const SizedBox(height: 16),
      _DetailFieldTile(
        label: 'Cardholder',
        value: card.cardholderName,
        onCopy: () => _copy('Cardholder', card.cardholderName),
      ),
      const SizedBox(height: 10),
      _DetailFieldTile(
        label: 'Card number',
        value: _revealCardNumber
            ? card.cardNumber
            : '•••• •••• •••• ${card.cardNumber.length >= 4 ? card.cardNumber.substring(card.cardNumber.length - 4) : card.cardNumber}',
        onCopy: () => _copy('Card number', card.cardNumber),
      ),
      const SizedBox(height: 10),
      ArcanaSecondaryButton(
        label: _revealCardNumber ? 'Hide card number' : 'Reveal card number',
        onPressed: () => setState(() => _revealCardNumber = !_revealCardNumber),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _DetailFieldTile(
              label: 'Expiry date',
              value: '${card.expiryMonth} / ${card.expiryYear}',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _DetailFieldTile(
              label: 'Security code',
              value: _revealCvv ? (card.cvv ?? '—') : '•••',
              trailingExtra: IconButton(
                icon: Icon(
                  _revealCvv
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: c.textSecondary,
                ),
                onPressed: () => setState(() => _revealCvv = !_revealCvv),
              ),
              onCopy: card.cvv != null
                  ? () => _copy('Security code', card.cvv!)
                  : null,
            ),
          ),
        ],
      ),
      if (card.billingAddress?.isNotEmpty == true) ...[
        const SizedBox(height: 10),
        _DetailFieldTile(label: 'Billing address', value: card.billingAddress!),
      ],
    ];
  }

  List<Widget> _buildIdentityDetails(
    ArcanaColors c,
    IdentityItem id,
    String folderName,
  ) {
    final fields = <(String, String?)>[
      ('First name', id.firstName),
      ('Middle name', id.middleName),
      ('Last name', id.lastName),
      ('Email', id.email),
      ('Phone', id.phone),
      ('Date of birth', id.dateOfBirth),
      ('Address', id.addressLine1),
      ('City', id.city),
      ('Country', id.country),
      ('Document type', id.documentType),
      ('Document number', id.documentNumber),
      ('Nationality', id.nationality),
      ('Notes', id.notes),
    ];

    return [
      for (final (label, val) in fields)
        if (val != null && val.isNotEmpty) ...[
          _DetailFieldTile(
            label: label,
            value: val,
            onCopy: () => _copy(label, val),
          ),
          const SizedBox(height: 10),
        ],
    ];
  }

  List<Widget> _buildNoteDetails(
    ArcanaColors c,
    SecureNoteItem note,
    String folderName,
  ) {
    return [
      _DetailFieldTile(label: 'Folder', value: folderName),
      const SizedBox(height: 10),
      _DetailFieldTile(
        label: 'Notes',
        value: note.notes ?? '',
        onCopy: () => _copy('Note', note.notes ?? ''),
      ),
    ];
  }
}

class _DetailFieldTile extends StatelessWidget {
  const _DetailFieldTile({
    required this.label,
    required this.value,
    this.onCopy,
    this.trailingExtra,
  });

  final String label;
  final String value;
  final VoidCallback? onCopy;
  final Widget? trailingExtra;

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ArcanaRadii.input),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: ArcanaTextStyles.caption(c.textSecondary)),
                const SizedBox(height: 4),
                Text(value, style: ArcanaTextStyles.bodyMedium(c.textPrimary)),
              ],
            ),
          ),
          ?trailingExtra,
          if (onCopy != null)
            IconButton(
              tooltip: 'Copy $label',
              icon: Icon(Icons.copy_rounded, size: 18, color: c.accentText),
              onPressed: onCopy,
            ),
        ],
      ),
    );
  }
}

class _LiveTotpTile extends StatefulWidget {
  const _LiveTotpTile({
    required this.rawSecret,
    required this.onCopyCode,
  });

  final String rawSecret;
  final ValueChanged<String> onCopyCode;

  @override
  State<_LiveTotpTile> createState() => _LiveTotpTileState();
}

class _LiveTotpTileState extends State<_LiveTotpTile> {
  static const _totp = TotpGenerator();
  TotpConfig? _config;
  Timer? _timer;
  DateTime _now = DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    _config = _totp.tryParse(widget.rawSecret);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _now = DateTime.now().toUtc();
      });
    });
  }

  @override
  void didUpdateWidget(covariant _LiveTotpTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawSecret != widget.rawSecret) {
      _config = _totp.tryParse(widget.rawSecret);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final config = _config;
    if (config == null) {
      return _DetailFieldTile(
        label: 'Two-factor authentication',
        value: 'Invalid TOTP secret format',
        trailingExtra: Icon(Icons.warning_amber_rounded, color: c.warning),
      );
    }

    final code = _totp.generateCode(config, now: _now);
    final formatted = TotpGenerator.formatGrouped(code);
    final remaining = _totp.remainingSeconds(config, now: _now);
    final progress = _totp.remainingProgress(config, now: _now);
    final ringColor = remaining <= 5 ? c.danger : c.accentText;

    final label = config.issuer != null && config.issuer!.isNotEmpty
        ? 'Two-factor authentication · ${config.issuer}'
        : 'Two-factor authentication';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ArcanaRadii.input),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: ArcanaTextStyles.caption(c.textSecondary)),
                const SizedBox(height: 6),
                Text(
                  formatted,
                  style: ArcanaTextStyles.sectionTitle(c.textPrimary).copyWith(
                    fontSize: 22,
                    letterSpacing: 1.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 34,
            height: 34,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 3,
                  backgroundColor: c.border,
                  color: ringColor,
                ),
                Text(
                  '${remaining}s',
                  style: ArcanaTextStyles.caption(
                    remaining <= 5 ? c.danger : c.textSecondary,
                  ).copyWith(fontSize: 10, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Copy Two-factor code',
            icon: Icon(Icons.copy_rounded, size: 18, color: c.accentText),
            onPressed: () => widget.onCopyCode(code),
          ),
        ],
      ),
    );
  }
}
