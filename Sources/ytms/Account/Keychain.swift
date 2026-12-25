import Foundation
import Security

/// One generic-password item per key, for this app only.
enum Keychain {
    /// This build's own: the dev build's apart from the released app's. Sharing one, each build rewrote it for
    /// itself whenever it saved, and the other asked for the Keychain password at its next launch.
    private static let service = Bundle.main.bundleIdentifier ?? "com.kasvith.ytms"

    /// The Keychain wouldn't say: locked, or macOS was told not to let ytms in. The item is still there.
    struct Refused: LocalizedError {
        let status: OSStatus

        var errorDescription: String? {
            "macOS didn't let ytms open your saved YouTube session. It's still there: unlock your login keychain in "
                + "Keychain Access, then open ytms again."
        }
    }

    /// What's saved under `key`; nil only when there's nothing. Throws `Refused` when it can't be read.
    static func string(for key: String) throws -> String? {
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
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard try isThere(status) else { return nil }
        return (result as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Whether a read found the item; throws when its answer says neither.
    static func isThere(_ status: OSStatus) throws -> Bool {
        switch status {
        case errSecSuccess: true
        case errSecItemNotFound: false
        default: throw Refused(status: status)
        }
    }

    /// Saves `value`, or deletes the item when it's nil. An item that's there is changed in place, so a save that fails
    /// leaves the last one.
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
        guard let value else {
            SecItemDelete(item as CFDictionary)
            return true
        }
        let change = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(item as CFDictionary, change as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var add = item
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}
