import AuthenticationServices
import Cocoa
import FlutterMacOS
import Security

/// Native macOS `com.arcana/autofill` plugin synchronizing minimal encrypted
/// credential records into App Group Keychain + `ASCredentialIdentityStore`.
final class ArcanaAutofillPlugin: NSObject, FlutterPlugin {
  private static let channelName = "com.arcana/autofill"
  private static let keychainService = "com.arcana.app.autofill"
  private static let keychainAccount = "index"
  private static let appGroupAccessGroup = "group.com.arcana.app"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger
    )
    let instance = ArcanaAutofillPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAutofillEnabledBySystem":
      if #available(macOS 11.0, *) {
        ASCredentialIdentityStore.shared.getState { state in
          DispatchQueue.main.async {
            result(state.isEnabled)
          }
        }
      } else {
        result(false)
      }

    case "openSystemAutofillSettings":
      let opened = openPasswordsSystemSettings()
      result(opened)

    case "syncAutofillIndex":
      guard let args = call.arguments as? [String: Any],
            let entries = args["entries"] as? [[String: Any]] else {
        result(nil)
        return
      }
      syncAutofillEntries(entries, result: result)

    case "clearAutofillIndex":
      clearKeychainSnapshot()
      if #available(macOS 11.0, *) {
        ASCredentialIdentityStore.shared.removeAllCredentialIdentities { _, _ in
          DispatchQueue.main.async {
            result(nil)
          }
        }
      } else {
        result(nil)
      }

    case "consumePendingSaves":
      result([Any]())

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func openPasswordsSystemSettings() -> Bool {
    let candidates = [
      "x-apple.systempreferences:com.apple.Passwords-Settings.extension",
      "x-apple.systempreferences:com.apple.preference.security?Privacy",
    ]
    for raw in candidates {
      if let url = URL(string: raw), NSWorkspace.shared.open(url) {
        return true
      }
    }
    return false
  }

  private func syncAutofillEntries(_ entries: [[String: Any]], result: @escaping FlutterResult) {
    do {
      var jsonData = try JSONSerialization.data(withJSONObject: entries, options: [])
      defer { wipeData(&jsonData) }
      try saveKeychainSnapshot(jsonData)
    } catch {
      result(
        FlutterError(
          code: "AUTOFILL_KEYCHAIN_ERROR",
          message: "Failed to persist encrypted autofill snapshot: \(error.localizedDescription)",
          details: nil
        )
      )
      return
    }

    if #available(macOS 11.0, *) {
      var identities: [ASPasswordCredentialIdentity] = []
      for entry in entries {
        guard let id = entry["id"] as? String,
              let username = entry["username"] as? String else {
          continue
        }
        let domains = (entry["domains"] as? [String]) ?? []
        for domain in domains where !domain.isEmpty {
          let serviceId = ASCredentialServiceIdentifier(identifier: domain, type: .domain)
          identities.append(
            ASPasswordCredentialIdentity(
              serviceIdentifier: serviceId,
              user: username,
              recordIdentifier: id
            )
          )
        }
      }
      ASCredentialIdentityStore.shared.replaceCredentialIdentities(with: identities) { _, _ in
        DispatchQueue.main.async {
          result(nil)
        }
      }
    } else {
      result(nil)
    }
  }

  private func saveKeychainSnapshot(_ data: Data) throws {
    clearKeychainSnapshot()
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: Self.keychainAccount,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      kSecValueData as String: data,
      kSecAttrAccessGroup as String: Self.appGroupAccessGroup,
    ]
    var status = SecItemAdd(query as CFDictionary, nil)
    if status == errSecMissingEntitlement {
      query.removeValue(forKey: kSecAttrAccessGroup as String)
      status = SecItemAdd(query as CFDictionary, nil)
    }
    if status != errSecSuccess {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
    }
  }

  private func clearKeychainSnapshot() {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: Self.keychainAccount,
      kSecAttrAccessGroup as String: Self.appGroupAccessGroup,
    ]
    SecItemDelete(query as CFDictionary)
    query.removeValue(forKey: kSecAttrAccessGroup as String)
    SecItemDelete(query as CFDictionary)
  }

  private func wipeData(_ data: inout Data) {
    let count = data.count
    if count > 0 {
      data.withUnsafeMutableBytes { ptr in
        if let base = ptr.baseAddress {
          memset(base, 0, count)
        }
      }
    }
  }
}
