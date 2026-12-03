#if os(macOS)
import Foundation

public struct GitError: LocalizedError, Sendable {
    public let command: String
    public let output: String
    public var errorDescription: String? {
        output.isEmpty ? "git \(command) failed" : output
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
