import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../app/vault_controller.dart';
import '../../core/crypto/ocr_parsers.dart';
import '../../core/crypto/password_gen.dart';
import '../../core/crypto/totp.dart';
import '../../core/platform/ocr_service.dart';
import '../../core/storage/vault_models.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_inputs.dart';
import '../generator/generator_screen.dart';
import 'folder_screens.dart';
import 'scan_screens.dart';

/// Unified create/edit screen for Login (`28`), Card (`29`), Identity (`32`),
/// and Secure Note (`35`), including `43 · Required item name` validation and
/// `36 / 40 · Custom fields`.
class ItemEditorScreen extends StatefulWidget {
  const ItemEditorScreen({
    super.key,
    required this.controller,
    required this.itemType,
    this.existingItem,
    this.initialFolderId,
  });

  final VaultController controller;
  final VaultItemType itemType;
  final VaultItem? existingItem;
  final String? initialFolderId;

  @override
  State<ItemEditorScreen> createState() => _ItemEditorScreenState();
}

class _ItemEditorScreenState extends State<ItemEditorScreen> {
  static const _uuid = Uuid();

  final _nameCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  bool _isFavorite = false;
  String? _folderId;
  String? _nameError;
  List<CustomField> _customFields = <CustomField>[];

  // Login fields
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();

  // Card fields
  final _cardholderCtrl = TextEditingController();
  final _cardNumberCtrl = TextEditingController();
  final _expiryMonthCtrl = TextEditingController();
  final _expiryYearCtrl = TextEditingController();
  final _cvvCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();
  final _billingCtrl = TextEditingController();

  // Identity fields
  final _firstNameCtrl = TextEditingController();
  final _middleNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();
  final _docTypeCtrl = TextEditingController(text: 'Passport');
  final _docNumCtrl = TextEditingController();
  final _nationalityCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final existing = widget.existingItem;
    _folderId =
        existing?.folderId ?? widget.initialFolderId ?? widget.controller.folders.firstOrNull?.id;

    if (existing != null) {
      _nameCtrl.text = existing.name;
      _notesCtrl.text = existing.notes ?? '';
      _isFavorite = existing.isFavorite;
      _customFields = List<CustomField>.from(existing.customFields);

      switch (existing) {
        case final LoginItem l:
          _usernameCtrl.text = l.username;
          _passwordCtrl.text = l.password;
          _urlCtrl.text = l.urls.firstOrNull ?? '';
          _totpCtrl.text = l.totpSecret ?? '';
        case final CardItem c:
          _cardholderCtrl.text = c.cardholderName;
          _cardNumberCtrl.text = c.cardNumber;
          _expiryMonthCtrl.text = c.expiryMonth;
          _expiryYearCtrl.text = c.expiryYear;
          _cvvCtrl.text = c.cvv ?? '';
          _brandCtrl.text = c.brand ?? '';
          _billingCtrl.text = c.billingAddress ?? '';
        case final IdentityItem id:
          _firstNameCtrl.text = id.firstName ?? '';
          _middleNameCtrl.text = id.middleName ?? '';
          _lastNameCtrl.text = id.lastName ?? '';
          _dobCtrl.text = id.dateOfBirth ?? '';
          _emailCtrl.text = id.email ?? '';
          _phoneCtrl.text = id.phone ?? '';
          _addressCtrl.text = id.addressLine1 ?? '';
          _cityCtrl.text = id.city ?? '';
          _countryCtrl.text = id.country ?? '';
          _docTypeCtrl.text = id.documentType ?? 'Passport';
          _docNumCtrl.text = id.documentNumber ?? '';
          _nationalityCtrl.text = id.nationality ?? '';
        case SecureNoteItem _:
          break;
      }
    }
  }

  @override
  void dispose() {
    for (final ctrl in [
      _nameCtrl,
      _notesCtrl,
      _usernameCtrl,
      _passwordCtrl,
      _urlCtrl,
      _totpCtrl,
      _cardholderCtrl,
      _cardNumberCtrl,
      _expiryMonthCtrl,
      _expiryYearCtrl,
      _cvvCtrl,
      _brandCtrl,
      _billingCtrl,
      _firstNameCtrl,
      _middleNameCtrl,
      _lastNameCtrl,
      _dobCtrl,
      _emailCtrl,
      _phoneCtrl,
      _addressCtrl,
      _cityCtrl,
      _countryCtrl,
      _docTypeCtrl,
      _docNumCtrl,
      _nationalityCtrl,
    ]) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _pickFolder() async {
    final chosen = await Navigator.of(context).push<Folder>(
      MaterialPageRoute<Folder>(
        builder: (_) => ChooseFolderScreen(
          controller: widget.controller,
          selectedFolderId: _folderId,
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() => _folderId = chosen.id);
    }
  }

  Future<void> _openGenerator() async {
    final generated = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => Scaffold(
          body: SafeArea(
            child: GeneratorScreen(
              generator: widget.controller.passwordGenerator,
              selectionMode: true,
              clipboardGuard: widget.controller.clipboardGuard,
              clipboardClearSeconds: widget.controller.clipboardClearSeconds,
            ),
          ),
        ),
      ),
    );
    if (generated != null && mounted) {
      setState(() => _passwordCtrl.text = generated);
    }
  }

  Future<void> _openCustomFields() async {
    final updated = await Navigator.of(context).push<List<CustomField>>(
      MaterialPageRoute<List<CustomField>>(
        builder: (_) => CustomFieldsEditorScreen(initialFields: _customFields),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _customFields = updated);
    }
  }

  Future<void> _save() async {
    final itemName = _nameCtrl.text.trim();
    if (itemName.isEmpty) {
      setState(() {
        _nameError =
            'Item name is required. This name appears in your vault, search, and activity.';
      });
      return;
    }

    final existing = widget.existingItem;
    final now = DateTime.now().toUtc();
    final id = existing?.id ?? _uuid.v4();
    final createdAt = existing?.createdAt ?? now;
    final syncVersion = existing?.syncVersion ?? 0;
    final notes =
        _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim();

    final VaultItem item = switch (widget.itemType) {
      VaultItemType.login => LoginItem(
          id: id,
          name: itemName,
          folderId: _folderId,
          isFavorite: _isFavorite,
          notes: notes,
          customFields: _customFields,
          createdAt: createdAt,
          updatedAt: now,
          syncVersion: syncVersion,
          username: _usernameCtrl.text.trim(),
          password: _passwordCtrl.text,
          urls: _urlCtrl.text.trim().isEmpty
              ? const <String>[]
              : <String>[_urlCtrl.text.trim()],
          totpSecret:
              _totpCtrl.text.trim().isEmpty ? null : _totpCtrl.text.trim(),
        ),
      VaultItemType.card => CardItem(
          id: id,
          name: itemName,
          folderId: _folderId,
          isFavorite: _isFavorite,
          notes: notes,
          customFields: _customFields,
          createdAt: createdAt,
          updatedAt: now,
          syncVersion: syncVersion,
          cardholderName: _cardholderCtrl.text.trim(),
          cardNumber: _cardNumberCtrl.text.replaceAll(RegExp(r'\s+'), ''),
          expiryMonth: _expiryMonthCtrl.text.trim(),
          expiryYear: _expiryYearCtrl.text.trim(),
          cvv: _cvvCtrl.text.trim().isEmpty ? null : _cvvCtrl.text.trim(),
          brand:
              _brandCtrl.text.trim().isEmpty ? 'Visa' : _brandCtrl.text.trim(),
          billingAddress:
              _billingCtrl.text.trim().isEmpty ? null : _billingCtrl.text.trim(),
        ),
      VaultItemType.identity => IdentityItem(
          id: id,
          name: itemName,
          folderId: _folderId,
          isFavorite: _isFavorite,
          notes: notes,
          customFields: _customFields,
          createdAt: createdAt,
          updatedAt: now,
          syncVersion: syncVersion,
          firstName: _nullIfEmpty(_firstNameCtrl.text),
          middleName: _nullIfEmpty(_middleNameCtrl.text),
          lastName: _nullIfEmpty(_lastNameCtrl.text),
          dateOfBirth: _nullIfEmpty(_dobCtrl.text),
          email: _nullIfEmpty(_emailCtrl.text),
          phone: _nullIfEmpty(_phoneCtrl.text),
          addressLine1: _nullIfEmpty(_addressCtrl.text),
          city: _nullIfEmpty(_cityCtrl.text),
          country: _nullIfEmpty(_countryCtrl.text),
          documentType: _nullIfEmpty(_docTypeCtrl.text),
          documentNumber: _nullIfEmpty(_docNumCtrl.text),
          nationality: _nullIfEmpty(_nationalityCtrl.text),
        ),
      VaultItemType.secureNote => SecureNoteItem(
          id: id,
          name: itemName,
          folderId: _folderId,
          isFavorite: _isFavorite,
          notes: _notesCtrl.text,
          customFields: _customFields,
          createdAt: createdAt,
          updatedAt: now,
          syncVersion: syncVersion,
        ),
    };

    await widget.controller.saveItem(item, isNew: existing == null);
    if (mounted) Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;
    final folderName = widget.controller.folders
            .where((f) => f.id == _folderId)
            .map((f) => f.name)
            .firstOrNull ??
        'Personal';

    final (title, subtitle, cta) = switch (widget.itemType) {
      VaultItemType.login => (
          widget.existingItem == null ? 'New login' : 'Edit login',
          'Your next sign-in, kept safe.',
          'Save login',
        ),
      VaultItemType.card => (
          widget.existingItem == null ? 'New card' : 'Edit card',
          'A safer home for your cards.',
          'Save card',
        ),
      VaultItemType.identity => (
          widget.existingItem == null ? 'New identity' : 'Edit identity',
          'Your details. Always yours.',
          'Save identity',
        ),
      VaultItemType.secureNote => (
          widget.existingItem == null ? 'Secure note' : 'Edit note',
          'A private place for anything.',
          'Save secure note',
        ),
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
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ArcanaHeader(
                    title: title,
                    subtitle: subtitle,
                    trailing: IconButton(
                      tooltip: 'Favorite',
                      icon: Icon(
                        _isFavorite
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: _isFavorite ? c.accentText : c.textSecondary,
                      ),
                      onPressed: () =>
                          setState(() => _isFavorite = !_isFavorite),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
                    children: [
                      const ArcanaSectionEyebrow('ITEM DETAILS'),
                      const SizedBox(height: 12),
                      ArcanaTextField(
                        controller: _nameCtrl,
                        label: 'Item name *',
                        hintText: switch (widget.itemType) {
                          VaultItemType.login => 'Google — Personal',
                          VaultItemType.card => 'Everyday card',
                          VaultItemType.identity => 'Personal identity',
                          VaultItemType.secureNote => 'Recovery instructions',
                        },
                        helperText:
                            'This name appears in your vault, search, and activity.',
                        errorText: _nameError,
                        onChanged: (_) {
                          if (_nameError != null) {
                            setState(() => _nameError = null);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      VaultItemRow(
                        icon: Icons.folder_outlined,
                        title: 'Folder',
                        subtitle: folderName,
                        onTap: _pickFolder,
                      ),
                      const SizedBox(height: 22),
                      ...switch (widget.itemType) {
                        VaultItemType.login => _buildLoginFields(c),
                        VaultItemType.card => _buildCardFields(c),
                        VaultItemType.identity => _buildIdentityFields(c),
                        VaultItemType.secureNote => _buildNoteFields(c),
                      },
                      const SizedBox(height: 14),
                      ArcanaSecondaryButton(
                        label: _customFields.isEmpty
                            ? 'More options  ›'
                            : 'Custom fields (${_customFields.length})  ›',
                        onPressed: _openCustomFields,
                      ),
                      const SizedBox(height: 22),
                      ArcanaPrimaryButton(label: cta, onPressed: _save),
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
  }

  List<Widget> _buildLoginFields(ArcanaColors c) {
    final strength =
        widget.controller.passwordGenerator.evaluateStrength(_passwordCtrl.text);
    return [
      const ArcanaSectionEyebrow('LOGIN CREDENTIALS'),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _usernameCtrl,
        label: 'Username or email *',
        hintText: 'adam.james@email.com',
        keyboardType: TextInputType.emailAddress,
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _passwordCtrl,
        label: 'Password *',
        hintText: 'Enter or generate password',
        obscureText: true,
        showVisibilityToggle: true,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 10),
      if (_passwordCtrl.text.isNotEmpty) ...[
        StrongPasswordBanner(
          text:
              '${strength.label} password · ${_passwordCtrl.text.length} characters',
          isWarning: strength.strength == PasswordStrength.weak,
        ),
        const SizedBox(height: 10),
      ],
      ArcanaSecondaryButton(
        label: 'Generate a password  ↗',
        height: 44,
        textStyle: ArcanaTextStyles.compactAction(c.textPrimary),
        onPressed: _openGenerator,
      ),
      const SizedBox(height: 20),
      const ArcanaSectionEyebrow('WEBSITE'),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _urlCtrl,
        label: 'Website URL',
        hintText: 'https://accounts.google.com',
        helperText: 'Include https:// for a secure match.',
        keyboardType: TextInputType.url,
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _totpCtrl,
        label: 'Two-factor secret (TOTP) · Optional',
        hintText: 'otpauth://totp/... or Base32 secret',
      ),
      const SizedBox(height: 8),
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _totpCtrl,
        builder: (context, value, _) {
          final text = value.text.trim();
          const totp = TotpGenerator();
          final parsed = totp.tryParse(text);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: OutlinedButton.icon(
                  onPressed: _scanTotpQrOrPaste,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: c.surface,
                    foregroundColor: c.textPrimary,
                    side: BorderSide(color: c.border),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                    textStyle: ArcanaTextStyles.compactAction(c.textPrimary),
                  ),
                  icon: const Icon(Icons.qr_code_scanner_outlined, size: 17),
                  label: const Text('Scan QR / Paste otpauth://'),
                ),
              ),
              if (text.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  parsed != null
                      ? 'Valid TOTP · Live code: ${TotpGenerator.formatGrouped(totp.generateCode(parsed))} (${totp.remainingSeconds(parsed)}s)'
                      : 'Invalid Base32 secret or otpauth://totp URI',
                  style: ArcanaTextStyles.caption(
                    parsed != null ? c.success : c.danger,
                  ),
                ),
              ],
            ],
          );
        },
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _notesCtrl,
        label: 'Notes · Optional',
        hintText: 'Personal Google account',
        multiline: true,
      ),
    ];
  }

  Future<void> _scanTotpQrOrPaste() async {
    final c = context.arcana;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ArcanaRadii.sheet),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add two-factor authentication',
                style: ArcanaTextStyles.sectionTitle(c.textPrimary),
              ),
              const SizedBox(height: 16),
              if (OnDeviceOcrService().supportsLiveCamera) ...[
                VaultItemRow(
                  icon: Icons.camera_alt_outlined,
                  title: 'Scan authenticator QR / URI',
                  subtitle: 'Capture setup key or otpauth:// on-device',
                  onTap: () => Navigator.of(ctx).pop('camera'),
                ),
                const SizedBox(height: 10),
              ],
              VaultItemRow(
                icon: Icons.image_outlined,
                title: 'Scan QR / URI from image',
                subtitle: 'Choose a screenshot or saved QR image locally',
                onTap: () => Navigator.of(ctx).pop('gallery'),
              ),
              const SizedBox(height: 10),
              VaultItemRow(
                icon: Icons.content_paste_outlined,
                title: 'Paste from clipboard',
                subtitle: 'Reads otpauth:// URI or Base32 secret',
                onTap: () => Navigator.of(ctx).pop('paste'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;

    if (choice == 'paste') {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = clip?.text?.trim() ?? '';
      if (!mounted) return;
      if (raw.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clipboard is empty.')),
        );
        return;
      }
      _totpCtrl.text = raw;
      return;
    }

    final qr = await OnDeviceOcrService().scanQrOrOtpUri(
      useCamera: choice == 'camera',
    );
    if (!mounted) return;
    if (qr == null || qr.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No QR code or otpauth URI detected in the image.'),
        ),
      );
      return;
    }
    _totpCtrl.text = qr.trim();
  }

  Future<void> _openCardScanner() async {
    final result = await Navigator.of(context).push<CardOcrResult>(
      MaterialPageRoute<CardOcrResult>(
        builder: (_) => const CardScanFlowScreen(),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      final number = result.cardNumber ?? '';
      final month = result.expiryMonth ?? '';
      final year = result.expiryYear ?? '';
      final holder = result.cardholderName ?? '';
      final brand = result.brand ?? '';
      if (number.isNotEmpty) _cardNumberCtrl.text = number;
      if (month.isNotEmpty) _expiryMonthCtrl.text = month;
      if (year.isNotEmpty) _expiryYearCtrl.text = year;
      if (holder.isNotEmpty) _cardholderCtrl.text = holder;
      if (brand.isNotEmpty) _brandCtrl.text = brand;
      if (_nameCtrl.text.trim().isEmpty && number.isNotEmpty) {
        final tail =
            number.length >= 4 ? number.substring(number.length - 4) : number;
        final labelBrand = brand.isNotEmpty ? brand : 'Card';
        _nameCtrl.text = '$labelBrand •••• $tail';
      }
    });
  }

  Future<void> _openIdentityScanner() async {
    final result = await Navigator.of(context).push<IdentityOcrResult>(
      MaterialPageRoute<IdentityOcrResult>(
        builder: (_) => const IdentityScanFlowScreen(),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      final first = result.firstName ?? '';
      final middle = result.middleName ?? '';
      final last = result.lastName ?? '';
      final docNum = result.documentNumber ?? '';
      final dob = result.dateOfBirth ?? '';
      final nat = result.nationality ?? '';
      final country = result.country ?? '';

      if (first.isNotEmpty) _firstNameCtrl.text = first;
      if (middle.isNotEmpty) _middleNameCtrl.text = middle;
      if (last.isNotEmpty) _lastNameCtrl.text = last;
      _docTypeCtrl.text = result.documentType;
      if (docNum.isNotEmpty) _docNumCtrl.text = docNum;
      if (dob.isNotEmpty) _dobCtrl.text = dob;
      if (nat.isNotEmpty) _nationalityCtrl.text = nat;
      if (country.isNotEmpty) _countryCtrl.text = country;
      if (_nameCtrl.text.trim().isEmpty) {
        final full = [first, last].where((s) => s.isNotEmpty).join(' ');
        _nameCtrl.text = full.isNotEmpty
            ? '$full · ${result.documentType}'
            : result.documentType;
      }
    });
  }

  List<Widget> _buildCardFields(ArcanaColors c) {
    return [
      const ArcanaSectionEyebrow('CARD DETAILS'),
      const SizedBox(height: 12),
      VaultItemRow(
        icon: Icons.document_scanner_outlined,
        title: 'Scan a card',
        subtitle: 'On-device camera OCR · zero cloud upload',
        iconColor: c.sky,
        iconBgColor: c.tintOf(c.sky),
        onTap: _openCardScanner,
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _cardholderCtrl,
        label: 'Cardholder name',
        hintText: 'Adam James',
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _cardNumberCtrl,
        label: 'Card number *',
        hintText: '4242 4242 4242 4242',
        keyboardType: TextInputType.number,
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: ArcanaTextField(
              controller: _expiryMonthCtrl,
              label: 'Expiry month *',
              hintText: '12',
              keyboardType: TextInputType.number,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ArcanaTextField(
              controller: _expiryYearCtrl,
              label: 'Expiry year *',
              hintText: '29',
              keyboardType: TextInputType.number,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ArcanaTextField(
              controller: _cvvCtrl,
              label: 'CVV',
              hintText: '•••',
              obscureText: true,
              keyboardType: TextInputType.number,
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _brandCtrl,
        label: 'Card brand',
        hintText: 'Visa',
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _billingCtrl,
        label: 'Billing address · Optional',
        hintText: '24 Linden Road, London',
      ),
      const SizedBox(height: 14),
      ArcanaTextField(
        controller: _notesCtrl,
        label: 'Notes · Optional',
        hintText: 'Everyday spending card',
        multiline: true,
      ),
    ];
  }

  List<Widget> _buildIdentityFields(ArcanaColors c) {
    return [
      const ArcanaSectionEyebrow('IDENTITY SCAN'),
      const SizedBox(height: 12),
      VaultItemRow(
        icon: Icons.badge_outlined,
        title: 'Scan Passport or National ID',
        subtitle: 'On-device MRZ & document OCR · never uploaded',
        iconColor: c.amber,
        iconBgColor: c.tintOf(c.amber),
        onTap: _openIdentityScanner,
      ),
      const SizedBox(height: 20),
      const ArcanaSectionEyebrow('PERSONAL INFORMATION'),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _firstNameCtrl,
        label: 'First name',
        hintText: 'Adam',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _middleNameCtrl,
        label: 'Middle name · Optional',
        hintText: 'Alexander',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _lastNameCtrl,
        label: 'Last name',
        hintText: 'James',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _dobCtrl,
        label: 'Date of birth',
        hintText: '17 May 1994',
      ),
      const SizedBox(height: 20),
      const ArcanaSectionEyebrow('CONTACT & ADDRESS'),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _emailCtrl,
        label: 'Email address',
        hintText: 'adam.james@email.com',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _phoneCtrl,
        label: 'Phone number',
        hintText: '+44 7700 900123',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _addressCtrl,
        label: 'Address line 1',
        hintText: '24 Linden Road',
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: ArcanaTextField(
              controller: _cityCtrl,
              label: 'City',
              hintText: 'London',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ArcanaTextField(
              controller: _countryCtrl,
              label: 'Country',
              hintText: 'United Kingdom',
            ),
          ),
        ],
      ),
      const SizedBox(height: 20),
      const ArcanaSectionEyebrow('DOCUMENT DETAILS · OPTIONAL'),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _docTypeCtrl,
        label: 'Document type',
        hintText: 'Passport',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _docNumCtrl,
        label: 'Document number',
        hintText: '••••••567',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _nationalityCtrl,
        label: 'Nationality',
        hintText: 'British',
      ),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _notesCtrl,
        label: 'Notes · Optional',
        multiline: true,
      ),
    ];
  }

  List<Widget> _buildNoteFields(ArcanaColors c) {
    return [
      const ArcanaSectionEyebrow('NOTE'),
      const SizedBox(height: 12),
      ArcanaTextField(
        controller: _notesCtrl,
        label: 'Notes *',
        hintText: 'Write private instructions, recovery codes, or keys...',
        multiline: true,
      ),
    ];
  }

  static String? _nullIfEmpty(String raw) {
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Matches Figma `36 · More fields` & `40 · Choose field type`.
class CustomFieldsEditorScreen extends StatefulWidget {
  const CustomFieldsEditorScreen({
    super.key,
    required this.initialFields,
  });

  final List<CustomField> initialFields;

  @override
  State<CustomFieldsEditorScreen> createState() =>
      _CustomFieldsEditorScreenState();
}

class _CustomFieldsEditorScreenState extends State<CustomFieldsEditorScreen> {
  static const _uuid = Uuid();
  late List<CustomField> _fields;

  @override
  void initState() {
    super.initState();
    _fields = List<CustomField>.from(widget.initialFields);
  }

  Future<void> _addField() async {
    final c = context.arcana;
    final type = await showModalBottomSheet<CustomFieldType>(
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
                'Choose field type',
                style: ArcanaTextStyles.headerTitle(c.textPrimary),
              ),
              const SizedBox(height: 14),
              VaultItemRow(
                icon: Icons.text_fields_rounded,
                title: 'Add text field',
                subtitle: 'Anything readable: text, links, or notes',
                onTap: () => Navigator.pop(ctx, CustomFieldType.text),
              ),
              const SizedBox(height: 10),
              VaultItemRow(
                icon: Icons.visibility_off_outlined,
                title: 'Add hidden field',
                subtitle: 'Private values, masked by default',
                onTap: () => Navigator.pop(ctx, CustomFieldType.hidden),
              ),
              const SizedBox(height: 10),
              VaultItemRow(
                icon: Icons.check_box_outlined,
                title: 'Add boolean field',
                subtitle: 'True or false toggle',
                onTap: () => Navigator.pop(ctx, CustomFieldType.boolean),
              ),
            ],
          ),
        ),
      ),
    );
    if (type == null || !mounted) return;

    final nameCtrl = TextEditingController();
    final valCtrl = TextEditingController(
      text: type == CustomFieldType.boolean ? 'true' : '',
    );
    final created = await showDialog<CustomField>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'New ${type.wireValue} field',
          style: ArcanaTextStyles.sectionTitle(c.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ArcanaTextField(
              controller: nameCtrl,
              label: 'Field name',
              hintText: 'Recovery code',
            ),
            const SizedBox(height: 12),
            ArcanaTextField(
              controller: valCtrl,
              label: 'Value',
              hintText: type == CustomFieldType.boolean ? 'true / false' : 'Value',
              obscureText: type == CustomFieldType.hidden,
              showVisibilityToggle: type == CustomFieldType.hidden,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: c.textSecondary)),
          ),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isEmpty) return;
              Navigator.pop(
                ctx,
                CustomField(
                  id: _uuid.v4(),
                  name: nameCtrl.text.trim(),
                  type: type,
                  value: valCtrl.text.trim(),
                ),
              );
            },
            style: FilledButton.styleFrom(backgroundColor: c.accent),
            child: Text('Add', style: TextStyle(color: c.onAccent)),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    valCtrl.dispose();
    if (created != null && mounted) {
      setState(() => _fields.add(created));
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
                    title: 'More fields',
                    subtitle: 'Make this item work for you.',
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    children: [
                      if (_fields.isEmpty)
                        Text(
                          'Optional fields · Stored encrypted with this item.',
                          style: ArcanaTextStyles.bodySmall(c.textSecondary),
                        ),
                      for (var i = 0; i < _fields.length; i++) ...[
                        VaultItemRow(
                          icon: _fields[i].type == CustomFieldType.hidden
                              ? Icons.visibility_off_outlined
                              : Icons.text_fields_rounded,
                          title: _fields[i].name,
                          subtitle: _fields[i].type == CustomFieldType.hidden
                              ? '••••••••'
                              : _fields[i].value,
                          trailing: IconButton(
                            icon: Icon(Icons.delete_outline, color: c.danger),
                            onPressed: () => setState(() => _fields.removeAt(i)),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      const SizedBox(height: 16),
                      ArcanaSecondaryButton(
                        label: '+ Add another field',
                        onPressed: _addField,
                      ),
                      const SizedBox(height: 16),
                      ArcanaPrimaryButton(
                        label: 'Done with custom fields',
                        onPressed: () => Navigator.of(context).pop(_fields),
                      ),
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
