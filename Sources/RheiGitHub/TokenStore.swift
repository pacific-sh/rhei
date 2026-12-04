import Foundation
import Security

public enum TokenStore {
    public struct KeychainError: LocalizedError, Sendable {
        let status: OSStatus

        public var errorDescription: String? {
            SecCopyErrorMessageString(status, nil) as String? ?? "Couldn’t save to the keychain (\(status))"
        }
    }

    private static let accessTokenAccount = "token"
    private static let refreshTokenAccount = "refreshToken"

    public static func load() -> Credentials? {
        guard let accessToken = read(accessTokenAccount) else { return nil }

        return Credentials(accessToken: accessToken, refreshToken: read(refreshTokenAccount))
    }

    public static func save(_ credentials: Credentials) throws {
        delete()

        try add(credentials.accessToken, as: accessTokenAccount)

        if let refreshToken = credentials.refreshToken {
            try add(refreshToken, as: refreshTokenAccount)
        }
    }

    public static func delete() {
        SecItemDelete(item(accessTokenAccount) as CFDictionary)
        SecItemDelete(item(refreshTokenAccount) as CFDictionary)
    }

    private static func item(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.rhei.github",
            kSecAttrAccount as String: account,
        ]
    }

    private static func read(_ account: String) -> String? {
        let search = item(account).merging([
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]) { _, added in added }

        var found: AnyObject?
        let status = SecItemCopyMatching(search as CFDictionary, &found)

        guard status == errSecSuccess,
              let data = found as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty
        else { return nil }

        return value
    }

    private static func add(_ value: String, as account: String) throws {
        let labelledItem = item(account).merging([
            kSecValueData as String: Data(value.utf8),
            kSecAttrLabel as String: "Rhei GitHub token",
        ]) { _, added in added }

        let status = SecItemAdd(labelledItem as CFDictionary, nil)

        guard status == errSecSuccess else {
            throw KeychainError(status: status)
        }
    }
}
