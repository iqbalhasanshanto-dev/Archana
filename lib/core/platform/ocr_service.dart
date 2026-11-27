import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import 'biometric_channel.dart';

/// Result of an on-device OCR capture or image import.
final class OcrScanOutcome {
  const OcrScanOutcome({
    required this.imagePath,
    required this.rawText,
  });

  final String imagePath;
  final String rawText;
}

/// Strictly on-device OCR & image-picker service (never uploads images).
///
/// Uses `google_mlkit_text_recognition` on Android and Apple Vision
/// (`VNRecognizeTextRequest` via `com.arcana/security`) on macOS.
final class OnDeviceOcrService {
  OnDeviceOcrService({
    ImagePicker? picker,
    MethodChannel? channel,
    this.imagePathPicker,
    this.textRecognizer,
  })  : _picker = picker ?? ImagePicker(),
        _channel = channel ?? BiometricChannel.defaultChannel;

  final ImagePicker _picker;
  final MethodChannel _channel;
  final Future<String?> Function(bool useCamera)? imagePathPicker;
  final Future<String> Function(String imagePath)? textRecognizer;

  bool get supportsLiveCamera => Platform.isAndroid;

  /// Picks or captures an image locally and runs on-device text recognition.
  Future<OcrScanOutcome?> scanDocument({required bool useCamera}) async {
    final path = imagePathPicker != null
        ? await imagePathPicker!(useCamera)
        : await _pickLocalImage(useCamera: useCamera);
    if (path == null || path.isEmpty) return null;

    final rawText = await recognizeTextFromImage(path);
    return OcrScanOutcome(imagePath: path, rawText: rawText);
  }

  Future<String?> _pickLocalImage({required bool useCamera}) async {
    final source = (useCamera && supportsLiveCamera)
        ? ImageSource.camera
        : ImageSource.gallery;
    final picked = await _picker.pickImage(source: source);
    return picked?.path;
  }

  /// Extracts text strictly on-device from the image at [imagePath].
  Future<String> recognizeTextFromImage(String imagePath) async {
    final injected = textRecognizer;
    if (injected != null) {
      return injected(imagePath);
    }

    if (Platform.isAndroid) {
      final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
      try {
        final input = InputImage.fromFilePath(imagePath);
        final recognized = await recognizer.processImage(input);
        return recognized.text;
      } finally {
        await recognizer.close();
      }
    }

    if (Platform.isMacOS) {
      final text = await _channel.invokeMethod<String>(
        'recognizeTextFromImage',
        <String, Object?>{'imagePath': imagePath},
      );
      return text ?? '';
    }

    throw UnsupportedError('On-device OCR is supported on Android and macOS.');
  }

  /// Attempts local QR or `otpauth://` URI extraction from a picked or captured image.
  Future<String?> scanQrOrOtpUri({required bool useCamera}) async {
    final path = imagePathPicker != null
        ? await imagePathPicker!(useCamera)
        : await _pickLocalImage(useCamera: useCamera);
    if (path == null || path.isEmpty) return null;

    if (Platform.isMacOS) {
      final qr = await detectQrFromImage(path);
      if (qr != null && qr.trim().isNotEmpty) {
        return qr.trim();
      }
    }

    final text = await recognizeTextFromImage(path);
    final match = RegExp(r'otpauth://totp/[^\s]+', caseSensitive: false)
        .firstMatch(text);
    return match?.group(0);
  }

  /// Attempts local QR detection from an image (used for `otpauth://` on macOS).
  Future<String?> detectQrFromImage(String imagePath) async {
    if (!Platform.isMacOS) return null;
    try {
      return await _channel.invokeMethod<String>(
        'detectQrFromImage',
        <String, Object?>{'imagePath': imagePath},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}
