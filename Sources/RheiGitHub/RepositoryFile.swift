import Foundation

/// One file in a repository, read and written through GitHub's contents API.
struct RepositoryFile: Sendable {
    struct Revision {
        let text: String
        let blob: String
    }

    struct Author {
        let name: String
        let email: String
    }

    struct Written {
        let commit: String
        let blob: String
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

    func read(at reference: String) async throws -> Revision? {
        guard let contents = try await contents(at: reference) else { return nil }

        guard let text = try await text(of: contents, at: reference) else {
            throw URLError(.cannotDecodeContentData)
        }

        return Revision(text: text, blob: contents.sha)
    }

    func blob(at reference: String) async throws -> String? {
        try await contents(at: reference)?.sha
    }

    func write(
        _ text: String, replacing blob: String?, on branch: String, by author: Author, at date: Date
    ) async throws -> Written {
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

        return Written(commit: reply.commit.sha, blob: reply.content.sha)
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
