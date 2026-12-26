import Foundation
import RheiSync
import Testing
@testable import RheiGitHub

struct GitHubNoteReadingTests {
    @Test("the head is the branch's commit, nothing new, or no branch yet")
    func head() async throws {
        let movedBranch = GitHubNote.answering { request in
            #expect(request.value(forHTTPHeaderField: "If-None-Match") == "old")

            return Reply(body: #"{"ref":"refs/heads/main","object":{"sha":"abc"}}"#, headers: ["ETag": "new"])
        }
        let unchangedBranch = GitHubNote.answering { _ in Reply(status: 304) }
        let missingBranch = GitHubNote.answering { _ in Reply(status: 404) }
        let repositoryWithoutCommits = GitHubNote.answering { _ in Reply(status: 409) }

        #expect(try await movedBranch.head(ifNoneMatch: "old") == .at(commit: "abc", etag: "new"))
        #expect(try await unchangedBranch.head(ifNoneMatch: "old") == .unchanged)
        #expect(try await missingBranch.head(ifNoneMatch: nil) == .empty)
        #expect(try await repositoryWithoutCommits.head(ifNoneMatch: nil) == .empty)
    }

    @Test("commits come oldest first, and stop at the one already known")
    func commitsAfterKnown() async throws {
        let remote = GitHubNote.answering { _ in
            Reply(body: """
                [{"sha":"c","commit":{"committer":{"date":"2026-11-16T10:00:00Z"}}},
                 {"sha":"b","commit":{"committer":{"date":"2026-11-15T10:00:00Z"}}},
                 {"sha":"a","commit":{"committer":{"date":"2026-11-14T10:00:00Z"}}}]
                """)
        }
        let dateOfB = try Date("2026-11-15T10:00:00Z", strategy: .iso8601)
        let dateOfC = try Date("2026-11-16T10:00:00Z", strategy: .iso8601)

        let commitsAfterA = try await remote.commits(after: "a")
        let everyCommit = try await remote.commits(after: nil)

        #expect(commitsAfterA == [RemoteCommit(sha: "b", date: dateOfB), RemoteCommit(sha: "c", date: dateOfC)])
        #expect(everyCommit.map(\.sha) == ["a", "b", "c"])
    }

    @Test("the note at many commits comes a few commits per query, leaving out commits without it")
    func textsAtCommits() async throws {
        let commits = (1...1000).map { "commit\($0)" }

        let remote = GitHubNote.answering { request in
            let body = try jsonBody(of: request)
            let variables = try #require(body?["variables"] as? [String: String])
            let lookups = variables.filter { $0.key != "owner" && $0.key != "name" }

            #expect(request.url?.path == "/graphql")
            #expect(variables["owner"] == "example")
            #expect(variables["name"] == "notes")
            #expect(lookups.count <= 25)

            let blobs = lookups.mapValues { expression -> Any in
                expression == "commit7:note.txt" ? NSNull() : ["text": "at \(expression)", "isTruncated": false]
            }
            let reply = try JSONSerialization.data(withJSONObject: ["data": ["repository": blobs]])

            return Reply(body: String(decoding: reply, as: UTF8.self))
        }

        let texts = try await remote.texts(at: commits)

        #expect(texts.count == 999)
        #expect(texts["commit1000"] == "at commit1000:note.txt")
        #expect(texts["commit7"] == nil)
    }

    @Test("a note GraphQL cuts short is read whole through the contents API")
    func truncatedNoteIsReadWhole() async throws {
        let remote = GitHubNote.answering { request in
            if request.url?.path == "/graphql" {
                return Reply(body: #"{"data":{"repository":{"c0":{"text":"lar","isTruncated":true}}}}"#)
            }

            return Reply(body: #"{"sha":"blob","encoding":"base64","content":"bGFyZ2Ugbm90ZQ=="}"#)
        }

        #expect(try await remote.texts(at: ["commit"]) == ["commit": "large note"])
    }

    @Test("a failed query is an error, not commits without the note")
    func failedQueryThrows() async {
        let remote = GitHubNote.answering { _ in
            Reply(body: #"{"data":null,"errors":[{"type":"RATE_LIMITED","message":"API rate limit exceeded"}]}"#)
        }

        await #expect(throws: RemoteError.self) {
            try await remote.texts(at: ["commit"])
        }
    }

    @Test("a note too large to come inline is read raw, at the same commit")
    func largeNoteIsReadRaw() async throws {
        let remote = GitHubNote.answering { request in
            let url = try #require(request.url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let asksForRawBytes = request.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json"

            #expect(query == [URLQueryItem(name: "ref", value: "commit")])

            if asksForRawBytes {
                return Reply(body: "large note")
            }

            return Reply(body: #"{"sha":"blob","encoding":"none","content":""}"#)
        }

        let file = try await remote.file(at: "commit")

        #expect(file == RemoteFile(text: "large note", blob: "blob"))
    }

    @Test("a note comes as base64, broken into lines")
    func noteIsDecoded() async throws {
        let remote = GitHubNote.answering { _ in
            Reply(body: #"{"sha":"blob","encoding":"base64","content":"cml2\nZXI=\n"}"#)
        }

        let file = try await remote.file(at: "commit")

        #expect(file == RemoteFile(text: "river", blob: "blob"))
    }

    @Test("a commit without the note has no file")
    func missingNote() async throws {
        let remote = GitHubNote.answering { _ in Reply(status: 404) }

        #expect(try await remote.file(at: "commit") == nil)
    }

    @Test("content that can't be decoded is an error, not an empty note")
    func undecodableContentThrows() async {
        let remote = GitHubNote.answering { _ in
            Reply(body: #"{"sha":"blob","encoding":"base64","content":"bad!"}"#)
        }

        await #expect(throws: URLError.self) {
            try await remote.file(at: "commit")
        }
    }

    @Test("before the first sync nothing is agreed, and the commits will carry the note's author")
    func checkpointBeforeFirstSync() {
        let remote = GitHubNote(
            api: .answering { _ in Reply() },
            repository: "example/notes",
            branch: "main",
            authorName: "Ada",
            authorEmail: "ada@example.com"
        )

        let checkpoint = remote.checkpointBeforeFirstSync

        #expect(checkpoint.baseCommit == nil)
        #expect(checkpoint.authorName == "Ada")
        #expect(GitHubNote(api: remote.api, checkpoint: checkpoint).checkpointBeforeFirstSync == checkpoint)
    }
}
