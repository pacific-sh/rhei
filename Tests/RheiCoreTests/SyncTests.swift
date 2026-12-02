import Foundation
import Testing
@testable import RheiCore

struct LineMergeTests {
    @Test("lines added on both devices are both kept") func bothAdditionsKept() {
        let merged = LineMerge.merge(base: "a\n\nb", ours: "a\n\nb\n\nmac", theirs: "a\n\nb\n\nphone")
        #expect(merged.contains("mac") && merged.contains("phone"))
        #expect(merged.hasPrefix("a\n\nb"))
    }

    @Test("a line done on one device stays done") func deletionWins() {
        let merged = LineMerge.merge(base: "buy milk\n\ncall mom\n\nrent flat", ours: "buy milk\n\nrent flat", theirs: "buy milk\n\ncall mom\n\nrent flat\n\nnew idea")
        #expect(merged == "buy milk\n\nrent flat\n\nnew idea")
    }

    @Test("the same line changed differently keeps both") func clashKeepsBoth() {
        let merged = LineMerge.merge(base: "a\nflat in glasgow\nb", ours: "a\nflat in glasgow!\nb", theirs: "a\nflat in edinburgh\nb")
        #expect(merged == "a\nflat in glasgow!\nflat in edinburgh\nb")
    }

    @Test("the same change on both devices appears once") func sameChangeOnce() {
        #expect(LineMerge.merge(base: "a", ours: "a\nb", theirs: "a\nb") == "a\nb")
    }

    @Test("one side unchanged takes the other") func oneSided() {
        #expect(LineMerge.merge(base: "a", ours: "a", theirs: "z") == "z")
        #expect(LineMerge.merge(base: "a", ours: "z", theirs: "a") == "z")
    }

    @Test func mergeIndependentDeletions() {
        let merged = LineMerge.merge(base: "milk\nbread", ours: "bread", theirs: "milk")
        #expect(merged == "")
    }

    @Test func adjacentReplacementsAreIndependent() {
        let merged = LineMerge.merge(base: "milk\nbread", ours: "tea\nbread", theirs: "milk\nrice")
        #expect(merged == "tea\nrice")
    }

    @Test func repeatedLinesInAConflictKeepTheirOrder() {
        let merged = LineMerge.merge(base: "start", ours: "start\na\nb", theirs: "start\nx\na\na")
        #expect(merged.components(separatedBy: "\n").filter { $0 == "a" }.count == 2)
        #expect(merged.contains("x\na"))
    }
}

/// GitHub in memory: one branch, one file.
actor FakeRemote: NoteRemote {
    struct Commit {
        let sha = UUID().uuidString
        let date: Date
        let text: String?
        var blob: String? { text.map(FakeRemote.blob) }
    }
    private(set) var commits: [Commit] = []
    private(set) var puts = 0
    private(set) var putAttempts = 0
    private var writeErrors: [any Error] = []
    private var sneakIn: String?

    init() {}
    init(text: String?) { commits = [Commit(date: .now, text: text)] }

    func rejectNextWrites(_ errors: [any Error]) { writeErrors = errors }

    static func blob(_ text: String) -> String { "b\(text.hashValue)" }

    func head(ifNoneMatch etag: String?) async throws -> RemoteHead {
        guard let last = commits.last else { return .empty }
        return etag == last.sha ? .unchanged : .at(commit: last.sha, etag: last.sha)
    }

    func file(at commit: String) async throws -> RemoteFile? {
        commits.first { $0.sha == commit }?.text.map { RemoteFile(text: $0, blob: Self.blob($0)) }
    }

    func commits(after commit: String?) async throws -> [RemoteCommit] {
        let start = commit.flatMap { sha in commits.firstIndex { $0.sha == sha }.map { $0 + 1 } } ?? 0
        return commits[start...].filter { $0.text != nil }.map { RemoteCommit(sha: $0.sha, date: $0.date) }
    }

    func put(_ text: String, replacing blob: String?, date: Date) async throws -> PushedCommit {
        putAttempts += 1
        if !writeErrors.isEmpty { throw writeErrors.removeFirst() }
        if let sneak = sneakIn {
            sneakIn = nil
            pushFromElsewhere(sneak)
        }
        guard blob == commits.last?.blob else { throw RemoteMoved() }
        puts += 1
        let commit = Commit(date: date, text: text)
        commits.append(commit)
        return PushedCommit(commit: commit.sha, blob: Self.blob(text), date: date)
    }

    /// Another device pushes.
    func pushFromElsewhere(_ text: String) {
        commits.append(Commit(date: .now, text: text))
    }

    var text: String? { commits.last?.text }

    func setSneakIn(_ text: String) { sneakIn = text }
}

struct SyncerTests {
    let scratch = FileManager.default.temporaryDirectory.appending(path: "rhei-sync-\(UUID().uuidString)")

    func device(_ name: String, remote: FakeRemote) throws -> (NoteFolder, Syncer) {
        let folder = NoteFolder(root: scratch.appending(path: name))
        try folder.prepare()
        return (folder, Syncer(folder: folder, remote: remote, state: SyncState(repository: "me/notes", branch: "main")))
    }

    @Test("an empty repository gets this device's note") func emptyRepoGetsNote() async throws {
        let remote = FakeRemote()
        let (folder, mac) = try device("mac", remote: remote)
        let outcome = try await mac.connect(localText: "santander")
        #expect(outcome.text == "santander")
        #expect(await remote.text == "santander")
        #expect(try folder.readHistory().map(\.text) == ["santander"])
    }

    @Test("a repository with a note replaces this device's note and history") func existingRepoWins() async throws {
        let remote = FakeRemote(text: "from the mac")
        await remote.pushFromElsewhere("from the mac\nsecond")
        let (folder, phone) = try device("phone", remote: remote)
        let outcome = try await phone.connect(localText: "scribbles on the phone")
        #expect(outcome.text == "from the mac\nsecond")
        #expect(outcome.replacedHistory?.map(\.text) == ["from the mac", "from the mac\nsecond"])
        #expect(try folder.readHistory().count == 2)
        #expect(await remote.puts == 0)
    }

    @Test("pulling merges what another device pushed, without committing") func pullMerges() async throws {
        let remote = FakeRemote()
        let (_, mac) = try device("mac", remote: remote)
        _ = try await mac.connect(localText: "a\n\nb")
        await remote.pushFromElsewhere("a\n\nb\n\nfrom phone")
        let outcome = try #require(try await mac.pull(localText: "a\n\nb\n\ntyped on mac"))
        #expect(outcome.text.contains("from phone") && outcome.text.contains("typed on mac"))
        #expect(outcome.added.count == 1)
        #expect(await remote.puts == 1) // only the first connect
        let synced = await mac.state.lastSynced
        #expect(try await mac.pull(localText: outcome.text) == nil) // nothing new now
        #expect(await mac.state.lastSynced == synced) // and a check alone is not a sync
    }

    @Test("pushing sends the note once, and only when it changed") func pushOnlyChanges() async throws {
        let remote = FakeRemote()
        let (folder, mac) = try device("mac", remote: remote)
        _ = try await mac.connect(localText: "a")
        _ = try await mac.push(localText: "a")
        #expect(await remote.puts == 1)
        let outcome = try await mac.push(localText: "a\nb")
        #expect(await remote.puts == 2)
        #expect(outcome.added.map(\.text) == ["a\nb"])
        #expect(try folder.readHistory().map(\.text) == ["a", "a\nb"])
    }

    @Test("two devices end up with the same note") func devicesConverge() async throws {
        let remote = FakeRemote()
        let (_, mac) = try device("mac", remote: remote)
        let (_, phone) = try device("phone", remote: remote)
        _ = try await mac.connect(localText: "list\n\nmilk")
        var phoneText = try await phone.connect(localText: "").text

        // Both edit offline, then each pushes.
        let macText = "list\n\nmilk\n\nbread"
        phoneText += "\n\nbattery"
        let fromMac = try await mac.push(localText: macText)
        let fromPhone = try await phone.push(localText: phoneText)
        let macAgain = try #require(try await mac.pull(localText: fromMac.text))

        #expect(fromPhone.text.contains("bread") && fromPhone.text.contains("battery"))
        #expect(macAgain.text == fromPhone.text)
        #expect(await remote.text == fromPhone.text)
    }

    @Test("a push racing another device's push retries after merging") func pushRace() async throws {
        let remote = FakeRemote()
        let (_, mac) = try device("mac", remote: remote)
        _ = try await mac.connect(localText: "a")
        // The phone pushes after the mac pulled but before the mac's push lands.
        await remote.setSneakIn("a\nphone")
        let outcome = try await mac.push(localText: "a\nmac")
        #expect(outcome.text.contains("phone") && outcome.text.contains("mac"))
        #expect(await remote.text == outcome.text)
    }
}

/// Reads a real repository through the GitHub API. Runs only with
/// RHEI_GITHUB_TOKEN and RHEI_GITHUB_REPO set; never writes.
struct GitHubReadTests {
    static let token = ProcessInfo.processInfo.environment["RHEI_GITHUB_TOKEN"]
    static let repo = ProcessInfo.processInfo.environment["RHEI_GITHUB_REPO"]
    static let path = ProcessInfo.processInfo.environment["RHEI_GITHUB_PATH"] ?? "note.txt"

    @Test("reads the head, the note and its commits", .enabled(if: token != nil && repo != nil))
    func readsRepository() async throws {
        let api = GitHubAPI(token: Self.token!)
        let user = try await api.user()
        let repository = try #require(try await api.repositories().first { $0.fullName == Self.repo })
        let note = GitHubNote(api: api, repository: repository.fullName, branch: repository.defaultBranch, authorName: user.name ?? user.login, authorEmail: user.email, path: Self.path)

        guard case .at(let commit, let etag) = try await note.head(ifNoneMatch: nil) else {
            Issue.record("expected a branch head")
            return
        }
        #expect(try await note.head(ifNoneMatch: etag) == .unchanged)
        let file = try #require(try await note.file(at: commit))
        #expect(!file.blob.isEmpty)
        let commits = try await note.commits(after: nil)
        #expect(!commits.isEmpty)
        #expect(commits == commits.sorted { $0.date <= $1.date })
        let tail = try await note.commits(after: commits[commits.count - 1].sha)
        #expect(tail.isEmpty)
    }
}
