import Cocoa
import FlutterMacOS
import LocalAuthentication
import Security
import Vision

/// Native macOS `com.arcana/security` plugin providing Touch ID + Keychain
/// VaultKey wrapping, concealed/transient pasteboard auto-clear, and
/// `NSWindow.sharingType` capture protection.
final class ArcanaSecurityPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.arcana/security"
  private static let keychainService = "com.arcana.app.vaultkey"
  private static let keychainAccount = "default"
  private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
  private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

  private weak var window: NSWindow?
  private var lastCopyChangeCount: Int?
  private var pendingClearWorkItem: DispatchWorkItem?
  private var isScreenProtected: Bool = true

  init(window: NSWindow?) {
    self.window = window
    super.init()
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    register(with: registrar, window: nil)
  }

  static func register(with registrar: FlutterPluginRegistrar, window: NSWindow?) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger
    )
    let instance = ArcanaSecurityPlugin(window: window)
    instance.applyWindowProtection(true)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isBiometricAvailable":
      let context = LAContext()
      var error: NSError?
      let available = context.canEvaluatePolicy(
        .deviceOwnerAuthenticationWithBiometrics,
        error: &error
      )
      result(available)

    case "getBiometricType":
      let context = LAContext()
      var error: NSError?
      guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
        result("none")
        return
      }
      switch context.biometryType {
      case .touchID:
        result("touchId")
      case .faceID, .opticID:
        result("biometrics")
      case .none:
        result("none")
      @unknown default:
        result("biometrics")
      }

    case "storeBiometricVaultKey":
      guard let args = call.arguments as? [String: Any],
            let typedData = args["vaultKey"] as? FlutterStandardTypedData else {
        result(
          FlutterError(
            code: "INVALID_ARGS",
            message: "Expected 32-byte vaultKey payload.",
            details: nil
          )
        )
        return
      }
      let reason = (args["localizedReason"] as? String) ?? "Enable Touch ID unlock for Arcana"
      var keyData = Data(typedData.data)
      if keyData.count != 32 {
        ArcanaSecurityPlugin.wipeData(&keyData)
        result(
          FlutterError(
            code: "INVALID_KEY_SIZE",
            message: "VaultKey must be 32 bytes.",
            details: nil
          )
        )
        return
      }
      storeKeychainVaultKey(&keyData, localizedReason: reason, result: result)

    case "retrieveBiometricVaultKey":
      let args = call.arguments as? [String: Any]
      let reason = (args?["localizedReason"] as? String) ?? "Unlock your Arcana vault"
      retrieveKeychainVaultKey(localizedReason: reason, result: result)

    case "deleteBiometricVaultKey":
      deleteKeychainVaultKey()
      result(nil)

    case "copySensitive":
      guard let args = call.arguments as? [String: Any],
            let secret = args["secret"] as? String else {
        result(
          FlutterError(
            code: "INVALID_ARGS",
            message: "Expected secret string.",
            details: nil
          )
        )
        return
      }
      let ttlSeconds = (args["ttlSeconds"] as? Int) ?? 30
      copySensitiveToPasteboard(secret: secret, ttlSeconds: ttlSeconds)
      result(nil)

    case "clearClipboardIfMatch":
      clearPasteboardIfUnchanged()
      result(nil)

    case "setScreenCaptureProtected":
      let args = call.arguments as? [String: Any]
      let protected = (args?["protected"] as? Bool) ?? true
      applyWindowProtection(protected)
      result(nil)

    case "recognizeTextFromImage":
      guard let args = call.arguments as? [String: Any],
            let imagePath = args["imagePath"] as? String else {
        result(
          FlutterError(
            code: "INVALID_ARGS",
            message: "Expected imagePath string.",
            details: nil
          )
        )
        return
      }
      recognizeTextOnDevice(imagePath: imagePath, result: result)

    case "detectQrFromImage":
      guard let args = call.arguments as? [String: Any],
            let imagePath = args["imagePath"] as? String else {
        result(
          FlutterError(
            code: "INVALID_ARGS",
            message: "Expected imagePath string.",
            details: nil
          )
        )
        return
      }
      detectQrOnDevice(imagePath: imagePath, result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Touch ID + Keychain

  private func storeKeychainVaultKey(
    _ keyData: inout Data,
    localizedReason: String,
    result: @escaping FlutterResult
  ) {
    let context = LAContext()
    var canEvalError: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &canEvalError) else {
      ArcanaSecurityPlugin.wipeData(&keyData)
      result(
        FlutterError(
          code: "BIOMETRIC_UNAVAILABLE",
          message: canEvalError?.localizedDescription ?? "Touch ID is unavailable on this Mac.",
          details: nil
        )
      )
      return
    }

    var localKeyCopy = keyData
    ArcanaSecurityPlugin.wipeData(&keyData)

    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: localizedReason) {
      [weak self] success, evalError in
      defer {
        ArcanaSecurityPlugin.wipeData(&localKeyCopy)
      }
      DispatchQueue.main.async {
        guard let self = self else { return }
        if !success {
          let code = (evalError as? LAError)?.code == .userCancel ? "USER_CANCELLED" : "BIOMETRIC_FAILED"
          result(
            FlutterError(
              code: code,
              message: evalError?.localizedDescription ?? "Touch ID verification failed.",
              details: nil
            )
          )
          return
        }

        self.deleteKeychainVaultKey()

        var accessError: Unmanaged<CFError>?
        let accessControl = SecAccessControlCreateWithFlags(
          kCFAllocatorDefault,
          kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
          .biometryCurrentSet,
          &accessError
        )

        var query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: Self.keychainService,
          kSecAttrAccount as String: Self.keychainAccount,
          kSecValueData as String: localKeyCopy,
          kSecUseAuthenticationContext as String: context,
        ]
        if let accessControl = accessControl {
          query[kSecAttrAccessControl as String] = accessControl
        } else {
          query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }

        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess {
          result(nil)
          return
        }
        if status == errSecMissingEntitlement {
          result(
            FlutterError(
              code: "KEYCHAIN_ENTITLEMENT_REQUIRED",
              message: "macOS Keychain biometric access control requires code signing entitlements in local dev builds.",
              details: Int(status)
            )
          )
          return
        }
        result(
          FlutterError(
            code: "KEYCHAIN_ERROR",
            message: "Unable to save biometric key to Keychain (OSStatus \(status)).",
            details: Int(status)
          )
        )
      }
    }
  }

  private func retrieveKeychainVaultKey(
    localizedReason: String,
    result: @escaping FlutterResult
  ) {
    let context = LAContext()
    context.localizedFallbackTitle = ""
    var canEvalError: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &canEvalError) else {
      result(
        FlutterError(
          code: "BIOMETRIC_UNAVAILABLE",
          message: canEvalError?.localizedDescription ?? "Touch ID is unavailable on this Mac.",
          details: nil
        )
      )
      return
    }

    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: localizedReason) {
      success, evalError in
      DispatchQueue.main.async {
        if !success {
          let laCode = (evalError as? LAError)?.code
          let code = (laCode == .userCancel || laCode == .appCancel) ? "USER_CANCELLED" : "BIOMETRIC_FAILED"
          result(
            FlutterError(
              code: code,
              message: evalError?.localizedDescription ?? "Touch ID authentication failed.",
              details: nil
            )
          )
          return
        }

        let query: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: Self.keychainService,
          kSecAttrAccount as String: Self.keychainAccount,
          kSecReturnData as String: true,
          kSecMatchLimit as String: kSecMatchLimitOne,
          kSecUseAuthenticationContext as String: context,
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, var keyData = item as? Data else {
          let code: String
          switch status {
          case errSecItemNotFound:
            code = "KEY_NOT_FOUND"
          case errSecMissingEntitlement:
            code = "KEYCHAIN_ENTITLEMENT_REQUIRED"
          case errSecUserCanceled:
            code = "USER_CANCELLED"
          default:
            code = "KEYCHAIN_ERROR"
          }
          result(
            FlutterError(
              code: code,
              message: "Unable to read biometric key from Keychain (OSStatus \(status)).",
              details: Int(status)
            )
          )
          return
        }

        defer {
          ArcanaSecurityPlugin.wipeData(&keyData)
        }
        result(FlutterStandardTypedData(bytes: keyData))
      }
    }
  }

  private func deleteKeychainVaultKey() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: Self.keychainAccount,
    ]
    SecItemDelete(query as CFDictionary)
  }

  // MARK: - Pasteboard Concealed Copy & TTL Wipe

  private func copySensitiveToPasteboard(secret: String, ttlSeconds: Int) {
    pendingClearWorkItem?.cancel()
    pendingClearWorkItem = nil

    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(secret, forType: .string)
    pasteboard.setData(Data(), forType: Self.transientType)
    pasteboard.setData(Data(), forType: Self.concealedType)

    let changeCount = pasteboard.changeCount
    lastCopyChangeCount = changeCount

    guard ttlSeconds > 0 else { return }

    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      if self.lastCopyChangeCount == changeCount && NSPasteboard.general.changeCount == changeCount {
        NSPasteboard.general.clearContents()
        self.lastCopyChangeCount = nil
      }
      self.pendingClearWorkItem = nil
    }
    pendingClearWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(ttlSeconds), execute: workItem)
  }

  private func clearPasteboardIfUnchanged() {
    pendingClearWorkItem?.cancel()
    pendingClearWorkItem = nil
    guard let expected = lastCopyChangeCount else { return }
    if NSPasteboard.general.changeCount == expected {
      NSPasteboard.general.clearContents()
    }
    lastCopyChangeCount = nil
  }

  // MARK: - Window Capture Protection

  private func applyWindowProtection(_ protected: Bool) {
    isScreenProtected = protected
    let apply = {
      let sharing: NSWindow.SharingType = protected ? .none : .readOnly
      if let target = self.window {
        target.sharingType = sharing
      }
      for win in NSApplication.shared.windows {
        win.sharingType = sharing
      }
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  // MARK: - On-Device Apple Vision OCR & QR Detection

  private func recognizeTextOnDevice(imagePath: String, result: @escaping FlutterResult) {
    let url = URL(fileURLWithPath: imagePath)
    DispatchQueue.global(qos: .userInitiated).async {
      let request = VNRecognizeTextRequest { req, err in
        DispatchQueue.main.async {
          if let err = err {
            result(
              FlutterError(
                code: "OCR_ERROR",
                message: err.localizedDescription,
                details: nil
              )
            )
            return
          }
          let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
          let lines = observations.compactMap { $0.topCandidates(1).first?.string }
          result(lines.joined(separator: "\n"))
        }
      }
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = false

      let handler = VNImageRequestHandler(url: url, options: [:])
      do {
        try handler.perform([request])
      } catch {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "OCR_ERROR",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }

  private func detectQrOnDevice(imagePath: String, result: @escaping FlutterResult) {
    let url = URL(fileURLWithPath: imagePath)
    DispatchQueue.global(qos: .userInitiated).async {
      let request = VNDetectBarcodesRequest { req, err in
        DispatchQueue.main.async {
          if let err = err {
            result(
              FlutterError(
                code: "QR_ERROR",
                message: err.localizedDescription,
                details: nil
              )
            )
            return
          }
          let observations = (req.results as? [VNBarcodeObservation]) ?? []
          let payload = observations.first(where: { $0.payloadStringValue != nil })?.payloadStringValue
          result(payload)
        }
      }
      request.symbologies = [.qr]

      let handler = VNImageRequestHandler(url: url, options: [:])
      do {
        try handler.perform([request])
      } catch {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "QR_ERROR",
              message: error.localizedDescription,
              details: nil
            )
          )
        }
      }
    }
  }

  private static func wipeData(_ data: inout Data) {
    guard !data.isEmpty else { return }
    let count = data.count
    data.resetBytes(in: 0..<count)
  }
}
