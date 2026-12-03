import Foundation
import Security

/// The GitHub token, in the keychain. The app is signed with a stable
/// certificate, so a rebuilt Rhei is still the same app to the keychain and
/// is not asked again.
public enum TokenStore {
    public struct KeychainError: LocalizedError, Sendable {
        let status: OSStatus
        public var errorDescription: String? {
            SecCopyErrorMessageString(status, nil) as String? ?? "Couldn’t save to the keychain (\(status))"
        }
    }

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.rhei.github",
            kSecAttrAccount as String: "token",
        ]
    }

    public static func load() -> String? {
        let search = query.merging([kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]) { $1 }
        var result: AnyObject?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let token = String(data: data, encoding: .utf8), !token.isEmpty else { return nil }
        return token
    }

    public static func save(_ token: String) throws {
        delete()
        let item = query.merging([
            kSecValueData as String: Data(token.utf8),
            kSecAttrLabel as String: "Rhei GitHub token",
        ]) { $1 }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public static func delete() {
        SecItemDelete(query as CFDictionary)
    }
}
