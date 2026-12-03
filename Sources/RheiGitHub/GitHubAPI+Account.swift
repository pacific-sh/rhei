import Foundation

extension GitHubAPI {
    public struct User: Decodable, Sendable {
        public let login: String
        public let id: Int
        public let name: String?

        public var privateCommitEmail: String {
            "\(id)+\(login)@users.noreply.github.com"
        }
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

    public func ownedRepositoriesMostRecentFirst() async throws -> [Repository] {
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
