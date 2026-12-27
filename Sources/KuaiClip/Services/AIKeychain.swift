import Foundation
import Security

enum AIKeychain {
    private static let service = "com.kuaiclip.clipboard.ai"

    static func read(_ account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Returns false when the keychain rejected the change; a key that was
    /// stored before is then still there.
    static func save(_ value: String, account: String) -> Bool {
        guard !value.isEmpty else { return delete(account) }
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let data = Data(value.utf8)
        var status = SecItemUpdate(
            base as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        if status == errSecItemNotFound {
            var item = base
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        }
        return succeeded(status, operation: "save")
    }

    /// Returns true when no key is stored for the account afterwards.
    static func delete(_ account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecItemNotFound || succeeded(status, operation: "delete")
    }

    private static func succeeded(_ status: OSStatus, operation: String) -> Bool {
        if status == errSecSuccess { return true }
        NSLog("%@", "[KuaiClip] Keychain \(operation) failed: \(status)" as NSString)
        return false
    }
}
