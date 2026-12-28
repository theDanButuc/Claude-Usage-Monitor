import Foundation
import Security
import os

/// Keeps the Claude.ai session key in the Keychain (issue #22).
///
/// macOS ties a Keychain item to the signature of the app that created it. An
/// ad-hoc signature changes with every build, so each update would lose access
/// to the key or ask for the Mac password. Builds without a Team ID therefore
/// keep using UserDefaults; the key moves the first time a signed build runs.
struct SessionKeyStore {
    static let legacyKey = "claudeSessionKey"

    var defaults = UserDefaults.standard
    var keychain = KeychainItem(service: "com.yourname.ClaudeUsageMonitor", account: legacyKey)
    var usesKeychain = Self.hasTeamSignature

    /// A key in UserDefaults is either not moved yet or newer than the one in the
    /// Keychain (saved by an older version or when the Keychain failed), so it wins.
    func load() -> (key: String?, movedToKeychain: Bool) {
        if let legacy = defaults.string(forKey: Self.legacyKey), !legacy.isEmpty {
            return (legacy, save(legacy))
        }
        return (usesKeychain ? keychain.read() : nil, false)
    }

    /// Returns true if the key is in the Keychain only. If the Keychain can't be
    /// used, the key stays in UserDefaults and `load` tries again at next launch.
    @discardableResult
    func save(_ key: String) -> Bool {
        if usesKeychain, keychain.write(key), keychain.read() == key {
            defaults.removeObject(forKey: Self.legacyKey)
            return true
        }
        defaults.set(key, forKey: Self.legacyKey)
        return false
    }

    func remove() {
        defaults.removeObject(forKey: Self.legacyKey)
        if usesKeychain { keychain.remove() }
    }

    /// True for Developer ID and other certificate signatures, false for ad-hoc.
    private static let hasTeamSignature: Bool = {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess
        else { return false }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] != nil
    }()
}

/// One generic password in the user's login keychain.
struct KeychainItem {
    let service: String
    let account: String

    /// Stored in place of a removed key.
    private static let removedMarker = Data([0])

    private static let log = Logger(subsystem: "ClaudeUsageMonitor", category: "Keychain")

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    func read() -> String? {
        var query = query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard check(status, "read"), let data = result as? Data, data != Self.removedMarker else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ value: String) -> Bool {
        let data = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(query as CFDictionary, data as CFDictionary)
        guard status == errSecItemNotFound else { return check(status, "update") }
        return check(SecItemAdd(query.merging(data) { $1 } as CFDictionary, nil), "add")
    }

    /// Overwrites the key instead of deleting the item: macOS can refuse to delete
    /// an item created by an earlier version of the app, even with the same Team
    /// ID. Empty data doesn't work: the update succeeds but keeps the old value.
    func remove() {
        let data = [kSecValueData as String: Self.removedMarker]
        _ = check(SecItemUpdate(query as CFDictionary, data as CFDictionary), "clear")
    }

    /// Logs failures by status code only, never the value.
    private func check(_ status: OSStatus, _ action: String) -> Bool {
        if status != errSecSuccess && status != errSecItemNotFound {
            Self.log.error("Keychain \(action, privacy: .public) failed: \(status, privacy: .public)")
        }
        return status == errSecSuccess
    }
}
