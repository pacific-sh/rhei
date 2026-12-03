#if os(macOS)
import Foundation
import RheiNote

extension GitRepository {
    /// Sends the whole history to an empty GitHub repository in one go, signed
    /// in with an API token. The commits arrive unchanged, so the timeline on
    /// every device matches. Returns the commit that was sent.
    public func pushHistory(toGitHub repository: String, branch: String, token: String) async throws -> String {
        let credentials = Data("x-access-token:\(token)".utf8).base64EncodedString()
        return try await push(
            to: "https://github.com/\(repository).git", branch: branch,
            header: "AUTHORIZATION: basic \(credentials)", for: "https://github.com/"
        )
    }
}
#endif
