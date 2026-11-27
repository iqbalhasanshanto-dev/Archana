import 'package:flutter/material.dart';

import '../../app/theme/arcana_tokens.dart';
import '../../app/theme/responsive.dart';
import '../../core/crypto/ocr_parsers.dart';
import '../../core/platform/ocr_service.dart';
import '../../shared/widgets/arcana_buttons.dart';
import '../../shared/widgets/arcana_cards.dart';
import '../../shared/widgets/arcana_header.dart';
import '../../shared/widgets/arcana_inputs.dart';

/// Matches Figma `41 · Choose document type`, `42 · Camera access`,
/// `30 · Scan card` -> `31 · Review card`, and `33/44 · Scan identity/ID` ->
/// `34/45 · Review` -> `46 · Identity from ID card`.
class CardScanFlowScreen extends StatefulWidget {
  const CardScanFlowScreen({
    super.key,
    this.ocrService,
  });

  final OnDeviceOcrService? ocrService;

  @override
  State<CardScanFlowScreen> createState() => _CardScanFlowScreenState();
}

class _CardScanFlowScreenState extends State<CardScanFlowScreen> {
  late final OnDeviceOcrService _ocr = widget.ocrService ?? OnDeviceOcrService();
  bool _grantedCameraHint = false;
  bool _scanning = false;
  String? _error;
  CardOcrResult? _reviewed;

  final _numberCtrl = TextEditingController();
  final _monthCtrl = TextEditingController();
  final _yearCtrl = TextEditingController();
  final _holderCtrl = TextEditingController();
  final _brandCtrl = TextEditingController();

  @override
  void dispose() {
    _numberCtrl.dispose();
    _monthCtrl.dispose();
    _yearCtrl.dispose();
    _holderCtrl.dispose();
    _brandCtrl.dispose();
    super.dispose();
  }

  Future<void> _runScan({required bool useCamera}) async {
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final outcome = await _ocr.scanDocument(useCamera: useCamera);
      if (!mounted) return;
      if (outcome == null) {
        setState(() => _scanning = false);
        return;
      }
      final parsed = OcrParsers.parsePaymentCard(outcome.rawText);
      _numberCtrl.text = parsed.cardNumber ?? '';
      _monthCtrl.text = parsed.expiryMonth ?? '';
      _yearCtrl.text = parsed.expiryYear ?? '';
      _holderCtrl.text = parsed.cardholderName ?? '';
      _brandCtrl.text = parsed.brand ?? '';
      setState(() {
        _reviewed = parsed;
        _scanning = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to read card text locally: $e';
        _scanning = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;

    if (_reviewed != null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: ArcanaResponsive.mobileMaxContentWidth,
              ),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                children: [
                  const ArcanaHeader(
                    title: 'Review card',
                    subtitle: 'Verify details extracted on this device.',
                  ),
                  const SizedBox(height: 12),
                  StrongPasswordBanner(
                    text: OcrParsers.isValidLuhn(_numberCtrl.text)
                        ? 'Luhn checksum verified · Processed locally'
                        : 'Confirm card digits before saving',
                    isWarning: !OcrParsers.isValidLuhn(_numberCtrl.text),
                  ),
                  const SizedBox(height: 16),
                  ArcanaTextField(
                    controller: _holderCtrl,
                    label: 'Cardholder name',
                    hintText: 'Adam James',
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: _numberCtrl,
                    label: 'Card number',
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ArcanaTextField(
                          controller: _monthCtrl,
                          label: 'Expiry month',
                          hintText: '12',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ArcanaTextField(
                          controller: _yearCtrl,
                          label: 'Expiry year',
                          hintText: '29',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: _brandCtrl,
                    label: 'Card brand',
                    hintText: 'Visa',
                  ),
                  const SizedBox(height: 22),
                  ArcanaPrimaryButton(
                    label: 'Use scanned card',
                    onPressed: () {
                      Navigator.of(context).pop(
                        CardOcrResult(
                          cardNumber: _numberCtrl.text.trim(),
                          expiryMonth: _monthCtrl.text.trim(),
                          expiryYear: _yearCtrl.text.trim(),
                          cardholderName: _holderCtrl.text.trim(),
                          brand: _brandCtrl.text.trim(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (!_grantedCameraHint) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: ArcanaResponsive.mobileMaxContentWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const ArcanaHeader(
                      title: 'Camera access',
                      subtitle: 'On-device scanning. Images never leave your device.',
                    ),
                    const SizedBox(height: 24),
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
                          Icon(
                            Icons.document_scanner_outlined,
                            size: 36,
                            color: c.accentText,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Local ML & Vision OCR',
                            style: ArcanaTextStyles.sectionTitle(c.textPrimary),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Arcana extracts card numbers and dates strictly on-device without uploading photos or calling cloud servers.',
                            style: ArcanaTextStyles.bodySmall(c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    ArcanaPrimaryButton(
                      label: _ocr.supportsLiveCamera
                          ? 'Continue to camera'
                          : 'Choose card photo',
                      onPressed: () {
                        setState(() => _grantedCameraHint = true);
                        _runScan(useCamera: _ocr.supportsLiveCamera);
                      },
                    ),
                    const SizedBox(height: 10),
                    ArcanaSecondaryButton(
                      label: 'Enter manually instead',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ArcanaHeader(
                    title: 'Scan a card',
                    subtitle: 'Position the front of your card in frame.',
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(ArcanaRadii.card),
                        border: Border.all(color: c.accentText, width: 1.5),
                      ),
                      child: Center(
                        child: _scanning
                            ? CircularProgressIndicator(color: c.accent)
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.credit_card_outlined,
                                    size: 46,
                                    color: c.accentText,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _error ?? 'Ready for local card scan',
                                    textAlign: TextAlign.center,
                                    style: ArcanaTextStyles.bodySmall(
                                      _error != null
                                          ? c.warning
                                          : c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_ocr.supportsLiveCamera) ...[
                    ArcanaPrimaryButton(
                      label: 'Capture with camera',
                      isLoading: _scanning,
                      onPressed: () => _runScan(useCamera: true),
                    ),
                    const SizedBox(height: 10),
                  ],
                  ArcanaSecondaryButton(
                    label: 'Choose image from library',
                    onPressed:
                        _scanning ? null : () => _runScan(useCamera: false),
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

/// Matches Figma `41 · Choose document type` -> `33/44 · Scan` ->
/// `34/45 · Review` -> `46 · Identity from ID card`.
class IdentityScanFlowScreen extends StatefulWidget {
  const IdentityScanFlowScreen({
    super.key,
    this.ocrService,
  });

  final OnDeviceOcrService? ocrService;

  @override
  State<IdentityScanFlowScreen> createState() => _IdentityScanFlowScreenState();
}

class _IdentityScanFlowScreenState extends State<IdentityScanFlowScreen> {
  late final OnDeviceOcrService _ocr = widget.ocrService ?? OnDeviceOcrService();
  String? _docType;
  bool _scanning = false;
  String? _error;
  IdentityOcrResult? _reviewed;

  final _firstCtrl = TextEditingController();
  final _middleCtrl = TextEditingController();
  final _lastCtrl = TextEditingController();
  final _docNumCtrl = TextEditingController();
  final _dobCtrl = TextEditingController();
  final _natCtrl = TextEditingController();
  final _countryCtrl = TextEditingController();

  @override
  void dispose() {
    _firstCtrl.dispose();
    _middleCtrl.dispose();
    _lastCtrl.dispose();
    _docNumCtrl.dispose();
    _dobCtrl.dispose();
    _natCtrl.dispose();
    _countryCtrl.dispose();
    super.dispose();
  }

  Future<void> _scan({required bool useCamera}) async {
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final outcome = await _ocr.scanDocument(useCamera: useCamera);
      if (!mounted) return;
      if (outcome == null) {
        setState(() => _scanning = false);
        return;
      }
      final parsed = OcrParsers.parseIdentityDocument(
        outcome.rawText,
        defaultDocumentType: _docType ?? 'Passport',
      );
      _firstCtrl.text = parsed.firstName ?? '';
      _middleCtrl.text = parsed.middleName ?? '';
      _lastCtrl.text = parsed.lastName ?? '';
      _docNumCtrl.text = parsed.documentNumber ?? '';
      _dobCtrl.text = parsed.dateOfBirth ?? '';
      _natCtrl.text = parsed.nationality ?? '';
      _countryCtrl.text = parsed.country ?? '';
      setState(() {
        _reviewed = parsed;
        _scanning = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to recognize document locally: $e';
        _scanning = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.arcana;

    if (_reviewed != null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: ArcanaResponsive.mobileMaxContentWidth,
              ),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                children: [
                  ArcanaHeader(
                    title: _docType == 'Passport'
                        ? 'Review passport'
                        : 'Review ID card',
                    subtitle: 'Confirm fields read strictly on your device.',
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(controller: _firstCtrl, label: 'First name'),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: _middleCtrl,
                    label: 'Middle name · Optional',
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(controller: _lastCtrl, label: 'Last name'),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: _docNumCtrl,
                    label: 'Document number',
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: _dobCtrl,
                    label: 'Date of birth',
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: _natCtrl,
                    label: 'Nationality',
                  ),
                  const SizedBox(height: 12),
                  ArcanaTextField(
                    controller: _countryCtrl,
                    label: 'Country',
                  ),
                  const SizedBox(height: 22),
                  ArcanaPrimaryButton(
                    label: 'Create identity from scan',
                    onPressed: () {
                      Navigator.of(context).pop(
                        IdentityOcrResult(
                          documentType: _docType ?? _reviewed!.documentType,
                          firstName: _firstCtrl.text.trim(),
                          middleName: _middleCtrl.text.trim().isEmpty
                              ? null
                              : _middleCtrl.text.trim(),
                          lastName: _lastCtrl.text.trim(),
                          documentNumber: _docNumCtrl.text.trim(),
                          dateOfBirth: _dobCtrl.text.trim(),
                          expiryDate: _reviewed!.expiryDate,
                          nationality: _natCtrl.text.trim(),
                          country: _countryCtrl.text.trim(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_docType == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: ArcanaResponsive.mobileMaxContentWidth,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const ArcanaHeader(
                      title: 'Choose document type',
                      subtitle: 'On-device OCR reads MRZ & visual fields privately.',
                    ),
                    const SizedBox(height: 20),
                    VaultItemRow(
                      icon: Icons.menu_book_outlined,
                      title: 'Passport',
                      subtitle: 'Reads TD3 machine-readable zone or label lines',
                      onTap: () => setState(() => _docType = 'Passport'),
                    ),
                    const SizedBox(height: 12),
                    VaultItemRow(
                      icon: Icons.badge_outlined,
                      title: 'National ID card',
                      subtitle: 'Reads TD1 MRZ & front-of-card fields',
                      onTap: () => setState(() => _docType = 'National ID card'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: ArcanaResponsive.mobileMaxContentWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ArcanaHeader(
                    title: 'Scan $_docType',
                    subtitle: 'Processed 100% locally with ML Kit / Apple Vision.',
                  ),
                  const SizedBox(height: 20),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: c.surface,
                        borderRadius: BorderRadius.circular(ArcanaRadii.card),
                        border: Border.all(color: c.accentText, width: 1.5),
                      ),
                      child: Center(
                        child: _scanning
                            ? CircularProgressIndicator(color: c.accent)
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.badge_outlined,
                                    size: 46,
                                    color: c.accentText,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _error ?? 'Ready for local $_docType scan',
                                    textAlign: TextAlign.center,
                                    style: ArcanaTextStyles.bodySmall(
                                      _error != null
                                          ? c.warning
                                          : c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_ocr.supportsLiveCamera) ...[
                    ArcanaPrimaryButton(
                      label: 'Capture with camera',
                      isLoading: _scanning,
                      onPressed: () => _scan(useCamera: true),
                    ),
                    const SizedBox(height: 10),
                  ],
                  ArcanaSecondaryButton(
                    label: 'Choose image from library',
                    onPressed: _scanning ? null : () => _scan(useCamera: false),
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
