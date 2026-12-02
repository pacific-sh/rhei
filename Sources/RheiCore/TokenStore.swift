import Foundation
import Security

/// The GitHub token, in the keychain. The app is signed with a stable
/// certificate, so a rebuilt Rhei is still the same app to the keychain and
/// is not asked again.
public enum TokenStore {
    private static let service = "app.rhei.github"
    private static let account = "token"

    public static func load() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let token = String(data: data, encoding: .utf8), !token.isEmpty else { return nil }
        return token
    }

    public static func save(_ token: String) throws {
        SecItemDelete(baseQuery as CFDictionary)
        var item = baseQuery
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrLabel as String] = "Rhei GitHub token"
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw GitHubError(status: Int(status), message: SecCopyErrorMessageString(status, nil) as String? ?? "Couldn't save to the keychain")
        }
    }

    public static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }
}
