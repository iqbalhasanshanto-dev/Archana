import AuthenticationServices
import Cocoa
import LocalAuthentication
import Security

/// macOS `ASAuthorizationCredentialProvider` extension serving credentials
/// stored in Arcana's App Group Keychain after biometric / user verification.
@available(macOS 11.0, *)
final class CredentialProviderViewController: ASCredentialProviderViewController,
  NSTableViewDataSource,
  NSTableViewDelegate
{
  private static let keychainService = "com.arcana.app.autofill"
  private static let keychainAccount = "index"
  private static let appGroupAccessGroup = "group.com.arcana.app"

  private struct AutofillRecord {
    let id: String
    let title: String
    let domains: [String]
    let username: String
    let password: String
  }

  private var matchingRecords: [AutofillRecord] = []
  private var serviceFilterDomains: [String] = []
  private let tableView = NSTableView()
  private let statusLabel = NSTextField(labelWithString: "Authenticate with Touch ID to access Arcana logins.")

  override func loadView() {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
    root.wantsLayer = true

    let titleLabel = NSTextField(labelWithString: "Arcana AutoFill")
    titleLabel.font = NSFont.systemFont(ofSize: 16, weight: .semibold)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    statusLabel.font = NSFont.systemFont(ofSize: 12)
    statusLabel.textColor = .secondaryLabelColor
    statusLabel.translatesAutoresizingMaskIntoConstraints = false

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("CredentialColumn"))
    column.title = "Saved Logins"
    column.width = 360
    tableView.addTableColumn(column)
    tableView.headerView = nil
    tableView.dataSource = self
    tableView.delegate = self
    tableView.doubleAction = #selector(useSelectedRow)
    tableView.target = self

    let scroll = NSScrollView()
    scroll.documentView = tableView
    scroll.hasVerticalScroller = true
    scroll.translatesAutoresizingMaskIntoConstraints = false

    let fillButton = NSButton(title: "Fill Selected", target: self, action: #selector(useSelectedRow))
    fillButton.bezelStyle = .rounded
    fillButton.keyEquivalent = "\r"
    fillButton.translatesAutoresizingMaskIntoConstraints = false

    let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelExtension))
    cancelButton.bezelStyle = .rounded
    cancelButton.keyEquivalent = "\u{1b}"
    cancelButton.translatesAutoresizingMaskIntoConstraints = false

    root.addSubview(titleLabel)
    root.addSubview(statusLabel)
    root.addSubview(scroll)
    root.addSubview(fillButton)
    root.addSubview(cancelButton)

    NSLayoutConstraint.activate([
      titleLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
      titleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
      statusLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
      statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
      statusLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
      scroll.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 12),
      scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
      scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
      scroll.bottomAnchor.constraint(equalTo: fillButton.topAnchor, constant: -12),
      fillButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
      fillButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
      cancelButton.trailingAnchor.constraint(equalTo: fillButton.leadingAnchor, constant: -8),
      cancelButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
    ])

    self.view = root
  }

  override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
    serviceFilterDomains = serviceIdentifiers.map { $0.identifier.lowercased() }
    authenticateAndLoad(forRecordId: nil)
  }

  override func provideCredentialWithoutUserInteraction(for credentialRequest: ASCredentialRequest) {
    // Strictly require Touch ID / user verification before returning secrets.
    let err = NSError(
      domain: ASExtensionErrorDomain,
      code: ASExtensionError.userInteractionRequired.rawValue
    )
    extensionContext.cancelRequest(withError: err)
  }

  override func prepareInterfaceToProvideCredential(for credentialRequest: ASCredentialRequest) {
    guard let pwdRequest = credentialRequest as? ASPasswordCredentialRequest else {
      extensionContext.cancelRequest(
        withError: NSError(
          domain: ASExtensionErrorDomain,
          code: ASExtensionError.credentialIdentityNotFound.rawValue
        )
      )
      return
    }
    let recordId = pwdRequest.credentialIdentity.recordIdentifier
    authenticateAndLoad(forRecordId: recordId)
  }

  private func authenticateAndLoad(forRecordId targetRecordId: String?) {
    let context = LAContext()
    let reason = "Authenticate with Touch ID to autofill from Arcana"
    context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, _ in
      DispatchQueue.main.async {
        guard let self = self else { return }
        guard success else {
          self.statusLabel.stringValue = "Authentication cancelled."
          self.extensionContext.cancelRequest(
            withError: NSError(
              domain: ASExtensionErrorDomain,
              code: ASExtensionError.userCanceled.rawValue
            )
          )
          return
        }

        let records = self.readRecordsFromKeychain(context: context)
        if let targetId = targetRecordId,
           let matched = records.first(where: { $0.id == targetId }) {
          let cred = ASPasswordCredential(user: matched.username, password: matched.password)
          self.extensionContext.completeRequest(withSelectedCredential: cred, completionHandler: nil)
          return
        }

        self.matchingRecords = records.filter { rec in
          if self.serviceFilterDomains.isEmpty { return true }
          return self.serviceFilterDomains.contains { req in
            rec.domains.contains { d in
              let dl = d.lowercased()
              return req == dl || req.hasSuffix("." + dl)
            }
          }
        }
        self.statusLabel.stringValue = self.matchingRecords.isEmpty
          ? "No matching Arcana logins for this site."
          : "Select a login to fill:"
        self.tableView.reloadData()
      }
    }
  }

  @objc private func useSelectedRow() {
    let row = tableView.selectedRow
    guard row >= 0 && row < matchingRecords.count else { return }
    let selected = matchingRecords[row]
    let credential = ASPasswordCredential(user: selected.username, password: selected.password)
    extensionContext.completeRequest(withSelectedCredential: credential, completionHandler: nil)
  }

  @objc private func cancelExtension() {
    extensionContext.cancelRequest(
      withError: NSError(
        domain: ASExtensionErrorDomain,
        code: ASExtensionError.userCanceled.rawValue
      )
    )
  }

  private func readRecordsFromKeychain(context: LAContext) -> [AutofillRecord] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: Self.keychainAccount,
      kSecReturnData as String: true,
      kSecUseAuthenticationContext as String: context,
      kSecAttrAccessGroup as String: Self.appGroupAccessGroup,
    ]
    var item: CFTypeRef?
    var status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecMissingEntitlement {
      query.removeValue(forKey: kSecAttrAccessGroup as String)
      status = SecItemCopyMatching(query as CFDictionary, &item)
    }
    guard status == errSecSuccess, var data = item as? Data else {
      return []
    }
    defer {
      let count = data.count
      if count > 0 {
        data.withUnsafeMutableBytes { ptr in
          if let base = ptr.baseAddress {
            memset(base, 0, count)
          }
        }
      }
    }

    guard let rawArray = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
      return []
    }
    return rawArray.compactMap { dict in
      guard let id = dict["id"] as? String,
            let title = dict["title"] as? String,
            let username = dict["username"] as? String,
            let password = dict["password"] as? String else {
        return nil
      }
      let domains = (dict["domains"] as? [String]) ?? []
      return AutofillRecord(
        id: id,
        title: title,
        domains: domains,
        username: username,
        password: password
      )
    }
  }

  func numberOfRows(in tableView: NSTableView) -> Int {
    matchingRecords.count
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let record = matchingRecords[row]
    let cell = NSTextField(labelWithString: "\(record.title) · \(record.username)")
    cell.lineBreakMode = .byTruncatingTail
    return cell
  }
}
