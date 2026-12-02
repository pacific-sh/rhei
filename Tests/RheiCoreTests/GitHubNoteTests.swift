import Foundation
import Testing
@testable import RheiCore

struct GitHubNoteTests {
    private let branch = "notes/2026+work"
    private func note(_ respond: @escaping @Sendable (URLRequest) throws -> (Int, String)) -> GitHubNote {
        let api = GitHubAPI(token: "test") { request in
            let (status, body) = try respond(request)
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (Data(body.utf8), response)
        }
        return GitHubNote(api: api, state: SyncState(repository: "example/notes", branch: branch))
    }

    @Test func rawContentIsReadAtTheSameCommit() async throws {
        let remote = note { request in
            let url = try #require(request.url)
            #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems == [URLQueryItem(name: "ref", value: "commit")])
            if request.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json" { return (200, "large note") }
            return (200, #"{"sha":"blob","encoding":"none","content":""}"#)
        }
        #expect(try await remote.file(at: "commit") == RemoteFile(text: "large note", blob: "blob"))
    }

    @Test func invalidPayloadCannotBecomeAnEmptyNote() async {
        let remote = note { _ in (200, #"{"sha":"blob","encoding":"base64","content":"bad!"}"#) }
        await #expect(throws: URLError.self) { try await remote.file(at: "commit") }
    }

    @Test func putUsesSavedBranch() async throws {
        let remote = note { request in
            let data = try #require(request.httpBody)
            let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(body["branch"] as? String == self.branch)
            #expect(body["sha"] as? String == "old")
            return (200, #"{"content":{"sha":"new"},"commit":{"sha":"commit"}}"#)
        }
        #expect(try await remote.put("edited", replacing: "old", date: .now).blob == "new")
    }

    @Test func validationFailurePreservesGitHubMessage() async throws {
        let remote = note { request in
            if request.httpMethod == "PUT" { return (422, #"{"message":"Invalid committer"}"#) }
            let url = try #require(request.url)
            #expect(url.absoluteString.contains("2026%2Bwork"))
            return (200, #"{"sha":"same","encoding":"base64","content":""}"#)
        }
        do {
            _ = try await remote.put("edited", replacing: "same", date: .now)
            Issue.record("Expected a rejected write")
        } catch let error as GitHubError {
            #expect(error.status == 422)
            #expect(error.message == "Invalid committer")
        }
    }

    @Test func aFileCreatedByAnotherDeviceCanBeRetried() async {
        let remote = note { request in
            if request.httpMethod == "PUT" { return (422, #"{"message":"Missing sha"}"#) }
            return (200, #"{"sha":"created","encoding":"base64","content":""}"#)
        }
        await #expect(throws: RemoteMoved.self) { try await remote.put("draft", replacing: nil, date: .now) }
    }
}
