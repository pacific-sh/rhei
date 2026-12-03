import Foundation
import Security

public enum TokenStore {
    public struct KeychainError: LocalizedError, Sendable {
        let status: OSStatus

        public var errorDescription: String? {
            SecCopyErrorMessageString(status, nil) as String? ?? "Couldn’t save to the keychain (\(status))"
        }
    }

    private static var tokenItem: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.rhei.github",
            kSecAttrAccount as String: "token",
        ]
    }

    public static func load() -> String? {
        let search = tokenItem.merging([
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]) { _, added in added }

        var found: AnyObject?
        let status = SecItemCopyMatching(search as CFDictionary, &found)

        guard status == errSecSuccess,
              let tokenData = found as? Data,
              let token = String(data: tokenData, encoding: .utf8),
              !token.isEmpty
        else { return nil }

        return token
    }

    public static func save(_ token: String) throws {
        delete()

        let labelledItem = tokenItem.merging([
            kSecValueData as String: Data(token.utf8),
            kSecAttrLabel as String: "Rhei GitHub token",
        ]) { _, added in added }

        let status = SecItemAdd(labelledItem as CFDictionary, nil)

        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
    }

    public static func delete() {
        SecItemDelete(tokenItem as CFDictionary)
    }
}
