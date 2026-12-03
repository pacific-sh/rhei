import Foundation
import Testing
@testable import RheiGitHub

/// What GitHub answers to one request.
struct Reply {
    var status = 200
    var body = ""
    var headers: [String: String] = [:]
}

extension GitHubAPI {
    /// An API whose requests are answered by `respond` instead of the network.
    static func answering(_ respond: @escaping @Sendable (URLRequest) throws -> Reply) -> GitHubAPI {
        GitHubAPI(token: "test") { request in
            let reply = try respond(request)
            let response = HTTPURLResponse(
                url: try #require(request.url), statusCode: reply.status, httpVersion: nil, headerFields: reply.headers
            )
            return (Data(reply.body.utf8), try #require(response))
        }
    }
}
