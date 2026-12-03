import Foundation
import RheiSync
import Testing
@testable import RheiGitHub

struct GitHubNoteWritingTests {
    @Test("a write names the branch, the file it replaces and who commits")
    func putSendsCommit() async throws {
        let branch = GitHubNote.testBranch
        let date = try Date("2026-11-14T10:00:00Z", strategy: .iso8601)

        let remote = GitHubNote.answering { request in
            let body = try jsonBody(of: request)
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
        let remote = GitHubNote.answering { request in
            let body = try jsonBody(of: request)

            #expect(body?.keys.contains("sha") == false)

            return Reply(status: 201, body: #"{"content":{"sha":"new"},"commit":{"sha":"commit"}}"#)
        }

        let pushed = try await remote.put("first", replacing: nil, date: .now)

        #expect(pushed.blob == "new")
    }

    @Test("a rejected write keeps GitHub's message when the note did not move")
    func rejectionKeepsMessage() async throws {
        let remote = GitHubNote.answering { request in
            if request.httpMethod == "PUT" {
                return Reply(status: 422, body: #"{"message":"Invalid committer"}"#)
            }

            let branchPlusSurvives = request.url?.absoluteString.contains("2026%2Bwork") == true

            #expect(branchPlusSurvives)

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
        let remote = GitHubNote.answering { request in
            if request.httpMethod == "PUT" {
                return Reply(status: 422, body: #"{"message":"Missing sha"}"#)
            }

            return Reply(body: #"{"sha":"created","encoding":"base64","content":""}"#)
        }

        await #expect(throws: RemoteMoved.self) {
            try await remote.put("draft", replacing: nil, date: .now)
        }
    }
}
