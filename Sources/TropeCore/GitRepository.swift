#if os(macOS)
import Foundation

public struct GitError: Error, LocalizedError, Sendable {
    public let command: String
    public let output: String
    public var errorDescription: String? {
        output.isEmpty ? "git \(command) failed" : output
    }
}

/// The notes folder: one plain-text file in a git repository.
///
/// Every commit is a version on the timeline. The file merges as a union
/// (`.gitattributes`), so when two devices add lines at the same spot,
/// both lines survive instead of conflicting.
///
/// Every method blocks while git runs; call them off the main thread
/// (see `NoteStore`).
public struct GitRepository: Sendable {
    public let root: URL
    public let fileName: String
    public var fileURL: URL { root.appending(path: fileName) }

    public init(root: URL, fileName: String = "note.txt") {
        self.root = root
        self.fileName = fileName
    }

    /// Creates the folder, the repository and the note if they are missing.
    public func prepare() throws {
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        if !files.fileExists(atPath: root.appending(path: ".git").path) {
            try git("init", "-q", "-b", "main")
        }
        let attributes = root.appending(path: ".gitattributes")
        if !files.fileExists(atPath: attributes.path) {
            try Data("\(fileName) merge=union\n".utf8).write(to: attributes)
        }
        if !files.fileExists(atPath: fileURL.path) {
            try Data().write(to: fileURL)
        }
        if (try? git("rev-parse", "--verify", "--quiet", "HEAD")) == nil {
            try git("add", "--", fileName, ".gitattributes")
            try git(identity + ["commit", "-q", "--no-verify", "--allow-empty", "-m", "trope: start"])
        }
    }

    public func read() throws -> String {
        try String(contentsOf: fileURL, encoding: .utf8)
    }

    public func write(_ text: String) throws {
        if (try? read()) == text { return }
        try Data(text.utf8).write(to: fileURL, options: .atomic)
    }

    /// Commits the note if it changed. Returns whether it did.
    @discardableResult
    public func commit(at date: Date = .now) throws -> Bool {
        try git("add", "--", fileName)
        // `diff --quiet` exits 1 when something is staged.
        if (try? git("diff", "--cached", "--quiet")) != nil { return false }
        try git(identity + ["commit", "-q", "--no-verify", "-m", "trope: \(Self.stamp(date))"])
        return true
    }

    public var hasRemote: Bool {
        remoteURL != nil
    }

    /// Where the note syncs to, or nil when it stays on this Mac.
    public var remoteURL: String? {
        (try? git("remote", "get-url", "origin"))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sends the whole history to an empty GitHub repository in one go, signed
    /// in with an API token (kept out of the command line and the config).
    /// The commits arrive unchanged, so the timeline on every device matches.
    public func pushHistory(toGitHub repository: String, branch: String, token: String) throws {
        let credentials = Data("x-access-token:\(token)".utf8).base64EncodedString()
        _ = try Git.run(
            ["-C", root.path, "push", "-q", "https://github.com/\(repository).git", "HEAD:refs/heads/\(branch)"],
            environment: [
                "GIT_CONFIG_COUNT": "1",
                "GIT_CONFIG_KEY_0": "http.https://github.com/.extraheader",
                "GIT_CONFIG_VALUE_0": "AUTHORIZATION: basic \(credentials)",
            ]
        )
    }

    /// Syncs the note to a repository from now on, and sends it the whole
    /// history. Whatever the repository already holds is merged in.
    public func connect(to url: String) throws {
        if hasRemote {
            try git("remote", "set-url", "origin", url)
        } else {
            try git("remote", "add", "origin", url)
        }
        try sync()
    }

    /// Brings in what other devices saved, then sends ours.
    public func sync() throws {
        guard hasRemote else { return }
        let branch = try git("symbolic-ref", "--short", "HEAD").trimmingCharacters(in: .whitespacesAndNewlines)
        try git("fetch", "-q", "origin")
        if (try? git("rev-parse", "--verify", "--quiet", "origin/\(branch)")) != nil {
            do {
                try git(identity + ["merge", "-q", "--no-edit", "--allow-unrelated-histories", "origin/\(branch)"])
            } catch {
                _ = try? git("merge", "--abort")
                throw error
            }
        }
        try git("push", "-q", "-u", "origin", branch)
    }

    /// Every committed version of the note, oldest first.
    public func versions() throws -> [Version] {
        let log = try git("log", "--reverse", "--format=%H %ct", "--", fileName)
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
            versions.append(Version(id: commit.hash, date: commit.date, text: String(decoding: data[cursor..<end], as: UTF8.self)))
            cursor = data.index(after: end)
        }
        return versions
    }

    /// Three-way merge of the note's text, keeping both sides where they clash.
    public static func merge(base: String, ours: String, theirs: String) throws -> String {
        let scratch = FileManager.default.temporaryDirectory.appending(path: "trope-merge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let oursURL = scratch.appending(path: "ours"), baseURL = scratch.appending(path: "base"), theirsURL = scratch.appending(path: "theirs")
        try Data(ours.utf8).write(to: oursURL)
        try Data(base.utf8).write(to: baseURL)
        try Data(theirs.utf8).write(to: theirsURL)
        // Exit status is the number of conflicts; with --union there are none to resolve.
        let merged = try Git.run(["merge-file", "-p", "--union", oursURL.path, baseURL.path, theirsURL.path], okStatus: { $0 >= 0 && $0 < 128 })
        return String(decoding: merged, as: UTF8.self)
    }

    // MARK: - Running git

    /// Commits work even where git has no user configured.
    private var identity: [String] {
        (try? git("config", "user.email")) == nil ? ["-c", "user.name=Trope", "-c", "user.email=trope@localhost"] : []
    }

    @discardableResult
    func git(_ arguments: String...) throws -> String {
        try git(arguments)
    }

    @discardableResult
    func git(_ arguments: [String]) throws -> String {
        String(decoding: try run(arguments), as: UTF8.self)
    }

    func run(_ arguments: [String], input: Data? = nil) throws -> Data {
        try Git.run(["-C", root.path] + arguments, input: input)
    }

    static func stamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().time(includingFractionalSeconds: false))
    }
}

enum Git {
    /// Runs git (or another tool, such as gh) and returns its output. Stdin
    /// and stderr go through files so a large input or a chatty error can
    /// never deadlock the pipes.
    static func run(
        _ arguments: [String],
        executable: String = "/usr/bin/git",
        environment extra: [String: String] = [:],
        input: Data? = nil,
        okStatus: (Int32) -> Bool = { $0 == 0 }
    ) throws -> Data {
        let files = FileManager.default
        let scratch = files.temporaryDirectory.appending(path: "trope-git-\(UUID().uuidString)")
        try files.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: scratch) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"
        if environment["GIT_SSH_COMMAND"] == nil {
            environment["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=15"
        }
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

        guard okStatus(process.terminationStatus) else {
            let message = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""
            let command = arguments.first == "-C" ? Array(arguments.dropFirst(2)) : arguments
            let tool = URL(fileURLWithPath: executable).lastPathComponent
            throw GitError(command: ([tool == "git" ? "" : tool] + command).filter { !$0.isEmpty }.joined(separator: " "), output: message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return data
    }
}

/// Serializes every git operation on one background queue, so the UI never
/// waits on git and two operations never race on the repository.
public final class NoteStore: Sendable {
    public let repository: GitRepository
    private let queue = DispatchQueue(label: "trope.store")

    public init(repository: GitRepository) {
        self.repository = repository
    }

    public func run<T: Sendable>(_ work: @escaping @Sendable (GitRepository) throws -> T) async throws -> T {
        let repository = repository
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work(repository) })
            }
        }
    }

    /// Blocks until done. Only for the last save when the app quits.
    public func runNow<T>(_ work: (GitRepository) throws -> T) rethrows -> T {
        try queue.sync { try work(repository) }
    }
}
#endif
