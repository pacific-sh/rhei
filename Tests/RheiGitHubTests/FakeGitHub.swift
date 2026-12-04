import Foundation
import RheiSync
import Testing
@testable import RheiGitHub

struct Reply {
    var status = 200
    var body = ""
    var headers: [String: String] = [:]
}

extension GitHubAPI {
    static func answering(
        as credentials: Credentials = Credentials(accessToken: "test", refreshToken: nil),
        saveRenewed: @escaping CredentialsSaver = { _ in },
        _ respond: @escaping @Sendable (URLRequest) throws -> Reply
    ) -> GitHubAPI {
        GitHubAPI(credentials: credentials, saveRenewed: saveRenewed) { request in
            let reply = try respond(request)

            let response = HTTPURLResponse(
                url: try #require(request.url),
                statusCode: reply.status,
                httpVersion: nil,
                headerFields: reply.headers
            )

            return (Data(reply.body.utf8), try #require(response))
        }
    }
}

func jsonBody(of request: URLRequest) throws -> [String: Any]? {
    let body = try #require(request.httpBody)

    return try JSONSerialization.jsonObject(with: body) as? [String: Any]
}

extension GitHubNote {
    /// The "+" must reach GitHub as it is, not as a space.
    static let testBranch = "notes/2026+work"

    static func answering(_ respond: @escaping @Sendable (URLRequest) throws -> Reply) -> GitHubNote {
        GitHubNote(api: .answering(respond), checkpoint: Checkpoint(repository: "example/notes", branch: testBranch))
    }
}
