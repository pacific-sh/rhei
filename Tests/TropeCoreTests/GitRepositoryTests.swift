#if os(macOS)
import Foundation
import Testing
@testable import TropeCore

struct GitRepositoryTests {
    let scratch = FileManager.default.temporaryDirectory.appending(path: "trope-tests-\(UUID().uuidString)")

    @Test("a new folder becomes a repository with an empty note") func aNewFolderBecomesARepository() throws {
        let repository = GitRepository(root: scratch.appending(path: "notes"))
        try repository.prepare()
        try repository.prepare() // idempotent
        #expect(try repository.read() == "")
        #expect(!repository.hasRemote)
        #expect(try repository.versions().count == 1)
    }

    @Test("every change is a version, unchanged text is not") func everyChangeIsAVersionUnchanged() throws {
        let repository = GitRepository(root: scratch.appending(path: "notes"))
        try repository.prepare()
        try repository.write("santander")
        #expect(try repository.commit())
        try repository.write("santander")
        #expect(try !repository.commit())
        try repository.write("santander\n\nwrite more! ✍️")
        #expect(try repository.commit())
        #expect(try repository.versions().map(\.text) == ["", "santander", "santander\n\nwrite more! ✍️"])
    }

    @Test("two devices adding lines at the end both keep them") func twoDevicesAddingLinesAtThe() throws {
        let remote = scratch.appending(path: "remote.git")
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        _ = try Git.run(["-C", remote.path, "init", "-q", "--bare", "-b", "main"])

        let mac = GitRepository(root: scratch.appending(path: "mac"))
        try mac.prepare()
        try mac.git("remote", "add", "origin", remote.path)
        try mac.write("santander\n")
        try mac.commit()
        try mac.sync()

        _ = try Git.run(["clone", "-q", remote.path, scratch.appending(path: "phone").path])
        let phone = GitRepository(root: scratch.appending(path: "phone"))
        try phone.prepare()

        try mac.write("santander\nbuy candies\n")
        try mac.commit()
        try phone.write("santander\nfind a handyman\n")
        try phone.commit()

        try mac.sync()
        try phone.sync()
        try mac.sync()

        let merged = try phone.read()
        #expect(merged.contains("buy candies") && merged.contains("find a handyman"))
        #expect(try mac.read() == merged)
    }

    @Test("connecting a repository sends it the whole history") func connectingSendsHistory() throws {
        let remote = scratch.appending(path: "remote.git")
        try FileManager.default.createDirectory(at: remote, withIntermediateDirectories: true)
        _ = try Git.run(["-C", remote.path, "init", "-q", "--bare", "-b", "main"])

        let mac = GitRepository(root: scratch.appending(path: "mac"))
        try mac.prepare()
        for line in ["santander", "santander\nwrite more!"] {
            try mac.write(line)
            try mac.commit()
        }
        #expect(mac.remoteURL == nil)
        try mac.connect(to: remote.path)
        #expect(mac.remoteURL == remote.path)

        let log = try Git.run(["-C", remote.path, "log", "--format=%s", "main"])
        #expect(String(decoding: log, as: UTF8.self).split(separator: "\n").count == 3)
    }

    @Test("GitHub addresses read as owner/repo") func githubNames() {
        #expect(GitHub.displayName(of: "git@github.com:esafev/notes.git") == "esafev/notes")
        #expect(GitHub.displayName(of: "https://github.com/esafev/notes") == "esafev/notes")
        #expect(GitHub.displayName(of: "/tmp/remote.git") == "/tmp/remote.git")
        #expect(GitHub.webURL(of: "git@github.com:esafev/notes.git")?.absoluteString == "https://github.com/esafev/notes")
    }

    @Test("editing during a sync merges instead of overwriting") func editingDuringASyncMergesInstead() throws {
        let merged = try GitRepository.merge(
            base: "a\nb\n",
            ours: "a\nb\ntyped while syncing\n",
            theirs: "a\nb\nfrom the phone\n"
        )
        #expect(merged.contains("typed while syncing") && merged.contains("from the phone"))
    }
}
#endif
