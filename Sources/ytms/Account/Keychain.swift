import Foundation
import Security

/// One generic-password item per key, for this app only.
enum Keychain {
    /// This build's own: the dev build's apart from the released app's. Sharing one, each build rewrote it for
    /// itself whenever it saved, and the other asked for the Keychain password at its next launch.
    private static let service = Bundle.main.bundleIdentifier ?? "com.kasvith.ytms"

    static func string(for key: String) -> String? {
        #if DEBUG
        if E2E.isOn { return E2E.cookies }
        #endif
        var result: CFTypeRef?
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saves `value`, or deletes the item when it's nil.
    @discardableResult
    static func set(_ value: String?, for key: String) -> Bool {
        #if DEBUG
        if E2E.isOn { return true }
        #endif
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(item as CFDictionary)
        guard let value else { return true }
        var add = item
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
