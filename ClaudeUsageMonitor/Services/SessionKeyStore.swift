import Foundation
import Security
import os

/// Keeps the Claude.ai session key in the Keychain (issue #22).
///
/// Only release builds can: the data protection keychain needs the access group
/// entitlement that `scripts/build.sh` adds with a Developer ID. In an ad-hoc
/// build every Keychain call fails, so the key stays in UserDefaults and moves
/// the first time a signed build runs.
struct SessionKeyStore {
    static let legacyKey = "claudeSessionKey"

    var defaults = UserDefaults.standard
    var keychain = KeychainItem(service: "com.yourname.ClaudeUsageMonitor", account: legacyKey)

    /// A key in UserDefaults is either not moved yet or newer than the one in the
    /// Keychain (saved by an older version or when the Keychain failed), so it wins.
    /// `inKeychain` is true if the key is in the Keychain only.
    func load() -> (key: String?, inKeychain: Bool) {
        if let legacy = defaults.string(forKey: Self.legacyKey), !legacy.isEmpty {
            return (legacy, save(legacy))
        }
        let key = keychain.read()
        return (key, key != nil)
    }

    /// Returns true if the key is in the Keychain only. If the Keychain can't be
    /// used, the key stays in UserDefaults and `load` tries again at next launch.
    @discardableResult
    func save(_ key: String) -> Bool {
        if keychain.write(key), keychain.read() == key {
            defaults.removeObject(forKey: Self.legacyKey)
            return true
        }
        defaults.set(key, forKey: Self.legacyKey)
        return false
    }

    func remove() {
        defaults.removeObject(forKey: Self.legacyKey)
        keychain.remove()
    }
}

/// One generic password in the data protection keychain. Items there belong to
/// the app's access group (Team ID and bundle ID), so updates keep access and
/// other apps can neither read the item nor plant one in its place.
struct KeychainItem {
    let service: String
    let account: String

    private static let log = Logger(subsystem: "ClaudeUsageMonitor", category: "Keychain")

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecUseDataProtectionKeychain as String: true,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read() -> String? {
        var query = query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard check(status, "read"), let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ value: String) -> Bool {
        var attributes: [String: Any] = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else { return check(status, "update") }
        // Readable while the screen is locked, in case the app starts then.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return check(SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil), "add")
    }

    func remove() {
        _ = check(SecItemDelete(query as CFDictionary), "delete")
    }

    /// Logs failures by status code only, never the value. A missing item and a
    /// missing entitlement (ad-hoc build) are expected.
    private func check(_ status: OSStatus, _ action: String) -> Bool {
        if ![errSecSuccess, errSecItemNotFound, errSecMissingEntitlement].contains(status) {
            Self.log.error("Keychain \(action, privacy: .public) failed: \(status, privacy: .public)")
        }
        return status == errSecSuccess
    }
}
