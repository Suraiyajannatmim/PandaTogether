import Foundation
import Security

/// Minimal Keychain wrapper. Items are stored in the App Group access group so the
/// widget and Siri intents can use the same session. Falls back to the app's own
/// keychain if the group is unavailable.
enum Keychain {
    private static let service = "PandaTogether"

    private static func query(_ account: String, shared: Bool) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if shared, !AppConfig.appGroup.isEmpty {
            q[kSecAttrAccessGroup as String] = AppConfig.appGroup
        }
        return q
    }

    @discardableResult
    static func save(_ data: Data, account: String) -> Bool {
        for shared in [true, false] {
            let q = query(account, shared: shared)
            SecItemDelete(q as CFDictionary)
            var add = q
            add[kSecValueData as String] = data
            // Readable after the first unlock so widgets can refresh in the background.
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            if SecItemAdd(add as CFDictionary, nil) == errSecSuccess { return true }
        }
        return false
    }

    static func load(account: String) -> Data? {
        for shared in [true, false] {
            var q = query(account, shared: shared)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data {
                return data
            }
        }
        return nil
    }

    static func delete(account: String) {
        for shared in [true, false] {
            SecItemDelete(query(account, shared: shared) as CFDictionary)
        }
    }
}
