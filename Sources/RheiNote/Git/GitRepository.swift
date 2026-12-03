#if os(macOS)
import Foundation

/// The notes folder as earlier versions kept it: one plain-text file in a
/// git repository, a commit for every version. The app now only reads those
/// commits as history and sends them on to a remote.
///
/// Git runs as a child process. The methods are async so that waiting for it
/// never blocks the caller's actor.
public struct GitRepository: Sendable {
    public let root: URL
    private let fileName = "note.txt"

    public init(root: URL) {
        self.root = root
    }

    /// Every committed version of the note, oldest first.
    public func versions() async throws -> [Version] {
        let log = String(decoding: try run(["log", "--reverse", "--format=%H %ct", "--", fileName]), as: UTF8.self)
        let commits: [(hash: String, date: Date)] = log.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ")
            guard fields.count == 2, let seconds = TimeInterval(fields[1]) else { return nil }
            return (String(fields[0]), Date(timeIntervalSince1970: seconds))
        }
        guard !commits.isEmpty else { return [] }

        // One `cat-file --batch` reads every version in a single process.
        let request = commits.map { "\($0.hash):\(fileName)\n" }.joined()
        let data = try run(["cat-file", "--batch"], input: Data(request.utf8))

        var versions: [Version] = []
        versions.reserveCapacity(commits.count)
        var cursor = data.startIndex
        for commit in commits {
            guard let headerEnd = data[cursor...].firstIndex(of: UInt8(ascii: "\n")) else { break }
            let header = data[cursor..<headerEnd].split(separator: UInt8(ascii: " "))
            cursor = data.index(after: headerEnd)
            // "<sha> blob <size>", or "<name> missing" when the file did not exist.
            guard header.count == 3, let size = Int(String(decoding: header[2], as: UTF8.self)) else { continue }
            let end = data.index(cursor, offsetBy: size)
            let text = String(decoding: data[cursor..<end], as: UTF8.self)
            versions.append(Version(id: commit.hash, date: commit.date, text: text))
            cursor = data.index(after: end)
        }
        return versions
    }

    /// Sends every commit to `branch` of the repository at `url`, and returns
    /// the one at its head. `header` goes with requests to `host` through the
    /// environment, so a token in it stays out of the command line and the
    /// config.
    public func push(to url: String, branch: String, header: String, for host: String) async throws -> String {
        let head = String(decoding: try run(["rev-parse", "--verify", "HEAD"]), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try run(["push", "-q", url, "\(head):refs/heads/\(branch)"], environment: [
            "GIT_CONFIG_COUNT": "1",
            "GIT_CONFIG_KEY_0": "http.\(host).extraheader",
            "GIT_CONFIG_VALUE_0": header,
        ])
        return head
    }

    private func run(
        _ arguments: [String], environment: [String: String] = [:], input: Data? = nil
    ) throws -> Data {
        try Git.run(["-C", root.path] + arguments, environment: environment, input: input)
    }
}
#endif
