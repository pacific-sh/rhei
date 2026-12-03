import Foundation
import Testing
@testable import RheiGitHub
import RheiSync

/// `GitHubNote` against canned responses.
struct GitHubNoteTests {
    private let branch = "notes/2026+work"

    private func note(_ respond: @escaping @Sendable (URLRequest) throws -> Reply) -> GitHubNote {
        GitHubNote(api: .answering(respond), state: SyncState(repository: "example/notes", branch: branch))
    }

    // MARK: Reading

    @Test("the head is the branch's commit, nothing new, or no branch yet")
    func head() async throws {
        let moved = note { request in
            #expect(request.value(forHTTPHeaderField: "If-None-Match") == "old")
            return Reply(body: #"{"ref":"refs/heads/main","object":{"sha":"abc"}}"#, headers: ["ETag": "new"])
        }
        #expect(try await moved.head(ifNoneMatch: "old") == .at(commit: "abc", etag: "new"))
        #expect(try await note { _ in Reply(status: 304) }.head(ifNoneMatch: "old") == .unchanged)
        #expect(try await note { _ in Reply(status: 404) }.head(ifNoneMatch: nil) == .empty)
        #expect(try await note { _ in Reply(status: 409) }.head(ifNoneMatch: nil) == .empty)
    }

    @Test("commits come oldest first, and stop at the one already known")
    func commitsAfterKnown() async throws {
        let remote = note { _ in
            Reply(body: """
                [{"sha":"c","commit":{"committer":{"date":"2026-11-16T10:00:00Z"}}},
                 {"sha":"b","commit":{"committer":{"date":"2026-11-15T10:00:00Z"}}},
                 {"sha":"a","commit":{"committer":{"date":"2026-11-14T10:00:00Z"}}}]
                """)
        }
        let dates = try ["2026-11-15T10:00:00Z", "2026-11-16T10:00:00Z"].map { try Date($0, strategy: .iso8601) }
        #expect(try await remote.commits(after: "a") == [
            RemoteCommit(sha: "b", date: dates[0]), RemoteCommit(sha: "c", date: dates[1]),
        ])
        #expect(try await remote.commits(after: nil).map(\.sha) == ["a", "b", "c"])
    }

    @Test("a note too large to come inline is read raw, at the same commit")
    func largeNoteIsReadRaw() async throws {
        let remote = note { request in
            let url = try #require(request.url)
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            #expect(query == [URLQueryItem(name: "ref", value: "commit")])
            if request.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json" {
                return Reply(body: "large note")
            }
            return Reply(body: #"{"sha":"blob","encoding":"none","content":""}"#)
        }
        #expect(try await remote.file(at: "commit") == RemoteFile(text: "large note", blob: "blob"))
    }

    @Test("a note comes as base64, broken into lines")
    func noteIsDecoded() async throws {
        let remote = note { _ in Reply(body: #"{"sha":"blob","encoding":"base64","content":"cml2\nZXI=\n"}"#) }
        #expect(try await remote.file(at: "commit") == RemoteFile(text: "river", blob: "blob"))
    }

    @Test("a commit without the note has no file")
    func missingNote() async throws {
        #expect(try await note { _ in Reply(status: 404) }.file(at: "commit") == nil)
    }

    @Test("content that can't be decoded is an error, not an empty note")
    func undecodableContentThrows() async {
        let remote = note { _ in Reply(body: #"{"sha":"blob","encoding":"base64","content":"bad!"}"#) }
        await #expect(throws: URLError.self) { try await remote.file(at: "commit") }
    }

    // MARK: Writing

    @Test("a write names the branch, the file it replaces and who commits")
    func putSendsCommit() async throws {
        let branch = branch
        let date = try Date("2026-11-14T10:00:00Z", strategy: .iso8601)
        let remote = note { request in
            let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? [String: Any]
            let committer = body?["committer"] as? [String: String]
            #expect(request.httpMethod == "PUT")
            #expect(body?["branch"] as? String == branch)
            #expect(body?["sha"] as? String == "old")
            #expect(body?["message"] as? String == "rhei: 2026-11-14T10:00:00Z")
            #expect(body?["content"] as? String == Data("edited".utf8).base64EncodedString())
            #expect(committer == ["name": "Rhei", "email": "rhei@localhost", "date": "2026-11-14T10:00:00Z"])
            #expect(body?["author"] as? [String: String] == committer)
            return Reply(body: #"{"content":{"sha":"new"},"commit":{"sha":"commit"}}"#)
        }
        let pushed = try await remote.put("edited", replacing: "old", date: date)
        #expect(pushed == PushedCommit(commit: "commit", blob: "new", date: date))
    }

    @Test("a write that creates the note names no file to replace")
    func putCreatesNote() async throws {
        let remote = note { request in
            let body = try JSONSerialization.jsonObject(with: try #require(request.httpBody)) as? [String: Any]
            #expect(body?.keys.contains("sha") == false)
            return Reply(status: 201, body: #"{"content":{"sha":"new"},"commit":{"sha":"commit"}}"#)
        }
        #expect(try await remote.put("first", replacing: nil, date: .now).blob == "new")
    }

    @Test("a rejected write keeps GitHub's message when the note did not move")
    func rejectionKeepsMessage() async throws {
        let remote = note { request in
            if request.httpMethod == "PUT" { return Reply(status: 422, body: #"{"message":"Invalid committer"}"#) }
            // The branch name's "+" must not turn into a space on the way.
            #expect(request.url?.absoluteString.contains("2026%2Bwork") == true)
            return Reply(body: #"{"sha":"same","encoding":"base64","content":""}"#)
        }
        let error = await #expect(throws: GitHubError.self) {
            try await remote.put("edited", replacing: "same", date: .now)
        }
        #expect(error?.status == 422)
        #expect(error?.message == "Invalid committer")
    }

    @Test("a rejected write means the remote moved when the note is no longer the one read")
    func rejectionAfterAnotherDevicesWrite() async {
        let remote = note { request in
            if request.httpMethod == "PUT" { return Reply(status: 422, body: #"{"message":"Missing sha"}"#) }
            return Reply(body: #"{"sha":"created","encoding":"base64","content":""}"#)
        }
        await #expect(throws: RemoteMoved.self) { try await remote.put("draft", replacing: nil, date: .now) }
    }
}
