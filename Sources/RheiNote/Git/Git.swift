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
    /// Stdin and stderr go through files, so a large input or a long error
    /// can never deadlock the pipes.
    static func run(
        _ arguments: [String],
        environment additionalEnvironment: [String: String] = [:],
        input: Data? = nil
    ) throws -> Data {
        let fileManager = FileManager.default
        let scratchDirectory = fileManager.temporaryDirectory.appending(path: "rhei-git-\(UUID().uuidString)")
        try fileManager.createDirectory(at: scratchDirectory, withIntermediateDirectories: true)

        defer { try? fileManager.removeItem(at: scratchDirectory) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.environment = environmentWithoutPrompts(adding: additionalEnvironment)

        let errorURL = scratchDirectory.appending(path: "stderr")
        fileManager.createFile(atPath: errorURL.path, contents: nil)
        let errorHandle = try FileHandle(forWritingTo: errorURL)

        defer { try? errorHandle.close() }

        process.standardError = errorHandle
        process.standardInput = try standardInput(holding: input, in: scratchDirectory)

        let outputPipe = Pipe()
        process.standardOutput = outputPipe

        try process.run()
        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let hasSucceeded = process.terminationStatus == 0

        guard hasSucceeded else {
            let errorOutput = (try? String(contentsOf: errorURL, encoding: .utf8)) ?? ""

            throw GitError(
                command: commandWithoutWorkingDirectory(arguments),
                output: errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        return output
    }

    private static func environmentWithoutPrompts(adding additionalEnvironment: [String: String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment.merge(additionalEnvironment) { _, added in added }

        return environment
    }

    private static func standardInput(holding input: Data?, in scratchDirectory: URL) throws -> FileHandle {
        guard let input else { return .nullDevice }

        let inputURL = scratchDirectory.appending(path: "stdin")
        try input.write(to: inputURL)

        return try FileHandle(forReadingFrom: inputURL)
    }

    private static func commandWithoutWorkingDirectory(_ arguments: [String]) -> String {
        let startsWithWorkingDirectory = arguments.first == "-C"
        let command = startsWithWorkingDirectory ? Array(arguments.dropFirst(2)) : arguments

        return command.filter { !$0.isEmpty }.joined(separator: " ")
    }
}
#endif
