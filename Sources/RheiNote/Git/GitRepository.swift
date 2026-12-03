#if os(macOS)
import Foundation

/// The notes folder as earlier versions of Rhei kept it: one file in a git
/// repository, a commit for every version.
public struct GitRepository: Sendable {
    public let root: URL

    private let noteFileName = "note.txt"

    public init(root: URL) {
        self.root = root
    }

    public func versions() async throws -> [Version] {
        let commits = try noteCommitsOldestFirst()

        guard !commits.isEmpty else { return [] }

        let notesAtEveryCommit = try run(["cat-file", "--batch"], input: batchRequest(for: commits))

        return versions(of: commits, parsing: notesAtEveryCommit)
    }

    /// `header` reaches git through the environment, so a token in it stays
    /// out of the command line and the config.
    public func push(to url: String, branch: String, header: String, for host: String) async throws -> String {
        let headCommit = String(decoding: try run(["rev-parse", "--verify", "HEAD"]), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let headerForHost = [
            "GIT_CONFIG_COUNT": "1",
            "GIT_CONFIG_KEY_0": "http.\(host).extraheader",
            "GIT_CONFIG_VALUE_0": header,
        ]

        _ = try run(["push", "-q", url, "\(headCommit):refs/heads/\(branch)"], environment: headerForHost)

        return headCommit
    }

    private typealias Commit = (hash: String, date: Date)

    private func noteCommitsOldestFirst() throws -> [Commit] {
        let log = String(
            decoding: try run(["log", "--reverse", "--format=%H %ct", "--", noteFileName]),
            as: UTF8.self
        )

        return log.split(separator: "\n").compactMap { logLine in
            let fields = logLine.split(separator: " ")

            guard fields.count == 2, let secondsSince1970 = TimeInterval(fields[1]) else { return nil }

            return (String(fields[0]), Date(timeIntervalSince1970: secondsSince1970))
        }
    }

    private func batchRequest(for commits: [Commit]) -> Data {
        let noteAtEachCommit = commits.map { "\($0.hash):\(noteFileName)\n" }.joined()

        return Data(noteAtEachCommit.utf8)
    }

    /// Each answer of `cat-file --batch` is a header line, "<sha> blob <size>",
    /// then that many bytes; or "<name> missing" when the commit has no note.
    private func versions(of commits: [Commit], parsing batchOutput: Data) -> [Version] {
        let newline = UInt8(ascii: "\n")
        let space = UInt8(ascii: " ")

        var versions: [Version] = []
        versions.reserveCapacity(commits.count)
        var cursor = batchOutput.startIndex

        for commit in commits {
            guard let headerEnd = batchOutput[cursor...].firstIndex(of: newline) else { break }

            let header = batchOutput[cursor..<headerEnd].split(separator: space)
            cursor = batchOutput.index(after: headerEnd)

            guard header.count == 3, let noteSize = Int(String(decoding: header[2], as: UTF8.self)) else { continue }

            let noteEnd = batchOutput.index(cursor, offsetBy: noteSize)
            let noteText = String(decoding: batchOutput[cursor..<noteEnd], as: UTF8.self)

            versions.append(Version(id: commit.hash, date: commit.date, text: noteText))
            cursor = batchOutput.index(after: noteEnd)
        }

        return versions
    }

    private func run(
        _ arguments: [String], environment: [String: String] = [:], input: Data? = nil
    ) throws -> Data {
        try Git.run(["-C", root.path] + arguments, environment: environment, input: input)
    }
}
#endif
