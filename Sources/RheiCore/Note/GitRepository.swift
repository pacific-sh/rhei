#if os(macOS)
import Foundation

public struct GitError: LocalizedError, Sendable {
    public let command: String
    public let output: String
    public var errorDescription: String? {
        output.isEmpty ? "git \(command) failed" : output
    }
}

/// The notes folder as earlier versions kept it: one plain-text file in a
/// git repository, a commit for every version. The app now only reads those
/// commits as history and sends them to an empty GitHub repository.
///
/// Git runs as a child process. The methods are async so that waiting for it
/// never blocks the caller's actor.
public struct GitRepository: Sendable {
    public let root: URL
    private let fileName = "note.txt"

    public init(root: URL) {
        self.root = root
    }

    /// Sends the whole history to an empty GitHub repository in one go, signed
    /// in with an API token (kept out of the command line and the config).
    /// The commits arrive unchanged, so the timeline on every device matches.
    /// Returns the commit that was sent.
    public func pushHistory(toGitHub repository: String, branch: String, token: String) async throws -> String {
        let head = String(decoding: try run(["rev-parse", "--verify", "HEAD"]), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let credentials = Data("x-access-token:\(token)".utf8).base64EncodedString()
        _ = try Git.run(
            ["-C", root.path, "push", "-q", "https://github.com/\(repository).git", "\(head):refs/heads/\(branch)"],
            environment: [
                "GIT_CONFIG_COUNT": "1",
                "GIT_CONFIG_KEY_0": "http.https://github.com/.extraheader",
                "GIT_CONFIG_VALUE_0": "AUTHORIZATION: basic \(credentials)",
            ]
        )
        return head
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

    private func run(_ arguments: [String], input: Data? = nil) throws -> Data {
        try Git.run(["-C", root.path] + arguments, input: input)
    }
}

extension NoteFolder {
    /// The folder as a git repository, when an earlier Rhei kept it as one.
    public var gitRepository: GitRepository? {
        let isRepository = FileManager.default.fileExists(atPath: root.appending(path: ".git").path)
        return isRepository ? GitRepository(root: root) : nil
    }

    /// Once, for a folder an earlier Rhei kept in git: its commits become the history.
    public func importGitHistory() async throws {
        guard !hasHistory, let git = gitRepository else { return }
        try writeHistory(await git.versions())
    }
}

enum Git {
    /// Runs git and returns its output. Stdin and stderr go through files so
    /// a large input or a chatty error can never deadlock the pipes.
    static func run(
        _ arguments: [String],
        environment extra: [String: String] = [:],
        input: Data? = nil
    ) throws -> Data {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appending(path: "rhei-git-\(UUID().uuidString)")
        try files.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment.merge(extra) { $1 }
        process.environment = environment

        let errorURL = scratch.appending(path: "stderr")
        files.createFile(atPath: errorURL.path, contents: nil)
        let errorHandle = try FileHandle(forWritingTo: errorURL)
        defer { try? errorHandle.close() }
        process.standardError = errorHandle

        if let input {
            let inputURL = scratch.appending(path: "stdin")
            try input.write(to: inputURL)
            process.standardInput = try FileHandle(forReadingFrom: inputURL)
        } else {
            process.standardInput = FileHandle.nullDevice
        }

        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let message = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""
            let command = arguments.first == "-C" ? Array(arguments.dropFirst(2)) : arguments
            throw GitError(
                command: command.filter { !$0.isEmpty }.joined(separator: " "),
                output: message.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return data
    }
}
#endif
