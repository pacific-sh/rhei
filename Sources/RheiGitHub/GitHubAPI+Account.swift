import Foundation

/// The signed-in account and its repositories.
extension GitHubAPI {
    public struct User: Decodable, Sendable {
        public let login: String
        public let id: Int
        public let name: String?
        /// The address GitHub keeps private for commits.
        public var email: String { "\(id)+\(login)@users.noreply.github.com" }
    }

    public struct Repository: Decodable, Sendable, Hashable, Identifiable {
        public let fullName: String
        public let defaultBranch: String
        public var id: String { fullName }

        public init(fullName: String, defaultBranch: String) {
            self.fullName = fullName
            self.defaultBranch = defaultBranch
        }
    }

    public func user() async throws -> User {
        try await send("/user").decoded()
    }

    /// Repositories the signed-in user owns, most recently updated first.
    public func repositories() async throws -> [Repository] {
        let query = ["affiliation": "owner", "sort": "updated", "per_page": "100"]
        return try await send("/user/repos", query: query).decoded()
    }

    public func createPrivateRepository(_ name: String) async throws -> Repository {
        struct NewRepository: Encodable {
            let name: String
            let `private` = true
            let description = "Notes written in Rhei"
        }
        return try await send("/user/repos", method: .post, body: NewRepository(name: name)).decoded()
    }
}
