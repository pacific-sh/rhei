import Foundation
import RheiSync

/// One file in a repository, read and written through GitHub's contents API,
/// and read at many commits at once through its GraphQL API.
struct RepositoryFile: Sendable {
    struct Author {
        let name: String
        let email: String
    }

    private struct Contents: Decodable {
        let sha: String
        let encoding: String
        let content: String
    }

    let api: GitHubAPI
    let repository: String
    let path: String

    private var contentsPath: String { "/repos/\(repository)/contents/\(path)" }

    func read(at reference: String) async throws -> RemoteFile? {
        guard let contents = try await contents(at: reference) else { return nil }

        guard let text = try await text(of: contents, at: reference) else {
            throw URLError(.cannotDecodeContentData)
        }

        return RemoteFile(text: text, blob: contents.sha)
    }

    func blob(at reference: String) async throws -> String? {
        try await contents(at: reference)?.sha
    }

    func texts(at commits: [String]) async throws -> [String: String] {
        struct Query: Encodable {
            let query: String
            let variables: [String: String]
        }

        struct Blob: Decodable {
            let text: String?
            let isTruncated: Bool
        }

        struct Reply: Decodable {
            struct Found: Decodable {
                let repository: [String: Blob?]
            }

            struct Failure: Decodable {
                let message: String
            }

            let data: Found?
            let errors: [Failure]?
        }

        let aliases = commits.indices.map { "c\($0)" }
        let declarations = aliases.map { "$\($0): String!" }.joined(separator: ", ")
        let lookups = aliases.map { "\($0): object(expression: $\($0)) { ... on Blob { text isTruncated } }" }
        let owner = String(repository.prefix { $0 != "/" })
        let name = String(repository.dropFirst(owner.count + 1))

        var variables = ["owner": owner, "name": name]

        for (alias, commit) in zip(aliases, commits) {
            variables[alias] = "\(commit):\(path)"
        }

        let query = """
            query($owner: String!, $name: String!, \(declarations)) {
              repository(owner: $owner, name: $name) { \(lookups.joined(separator: " ")) }
            }
            """

        let response = try await api.send("/graphql", method: .post, body: Query(query: query, variables: variables))
        let reply = try response.decoded(as: Reply.self)

        if let failure = reply.errors?.first {
            throw RemoteError.other(status: response.status, message: failure.message)
        }

        let blobs = reply.data?.repository.compactMapValues { $0 } ?? [:]
        var texts: [String: String] = [:]

        for (alias, commit) in zip(aliases, commits) {
            guard let blob = blobs[alias] else { continue }

            if let text = blob.text, !blob.isTruncated {
                texts[commit] = text
            } else {
                // GraphQL leaves out the text of large files and ones it takes for binary.
                texts[commit] = try await read(at: commit)?.text
            }
        }

        return texts
    }

    func write(
        _ text: String, replacing blob: String?, on branch: String, by author: Author, at date: Date
    ) async throws -> PushedCommit {
        struct NewCommit: Encodable {
            struct Person: Encodable {
                let name: String
                let email: String
                let date: String
            }

            let message: String
            let branch: String
            let content: String
            let sha: String?
            let committer: Person
            let author: Person
        }

        struct Reply: Decodable {
            struct GitObject: Decodable {
                let sha: String
            }

            let content: GitObject
            let commit: GitObject
        }

        let timestamp = date.formatted(.iso8601)
        let person = NewCommit.Person(name: author.name, email: author.email, date: timestamp)

        let newCommit = NewCommit(
            message: "rhei: \(timestamp)",
            branch: branch,
            content: Data(text.utf8).base64EncodedString(),
            sha: blob,
            committer: person,
            author: person
        )

        let reply = try await api.send(contentsPath, method: .put, body: newCommit).decoded(as: Reply.self)

        return PushedCommit(commit: reply.commit.sha, blob: reply.content.sha, date: date)
    }

    private func contents(at reference: String) async throws -> Contents? {
        let fileIsMissing = 404

        let response = try await api.send(
            contentsPath,
            query: ["ref": reference],
            headers: ["Accept": "application/vnd.github.object+json"],
            acceptingStatuses: [fileIsMissing]
        )

        return response.status == fileIsMissing ? nil : try response.decoded()
    }

    private func text(of contents: Contents, at reference: String) async throws -> String? {
        let bytes: Data? = switch contents.encoding {
        case "base64":
            Data(base64Encoded: contents.content.filter { !$0.isNewline })

        case "none":
            try await rawContents(at: reference)

        default:
            nil
        }

        return bytes.flatMap { String(data: $0, encoding: .utf8) }
    }

    /// A file too large to come inline has the encoding "none".
    private func rawContents(at reference: String) async throws -> Data {
        let response = try await api.send(
            contentsPath,
            query: ["ref": reference],
            headers: ["Accept": "application/vnd.github.raw+json"]
        )

        return response.data
    }
}
