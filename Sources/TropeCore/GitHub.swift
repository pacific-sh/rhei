#if os(macOS)
import Foundation

/// The GitHub CLI (`gh`), used once to create the private repository the
/// note syncs to. Day to day, sync is plain git over SSH.
///
/// The repository holds `note.txt` on `main`, nothing else that is
/// Mac-specific, so the iPhone app can read and write the same file
/// through the GitHub API.
public struct GitHub: Sendable {
    public let executable: String

    /// `gh`, where Homebrew puts it. Apps don't see the shell's PATH.
    public static func find() -> GitHub? {
        ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map(GitHub.init(executable:))
    }

    public init(executable: String) {
        self.executable = executable
    }

    /// The signed-in account, or nil when gh is not signed in.
    public func login() -> String? {
        let login = try? run(["api", "user", "--jq", ".login"])
        return login.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The SSH address of `name` ("owner/repo", or "repo" under the signed-in
    /// account), creating it as a private repository if it does not exist.
    public func privateRepository(_ name: String) throws -> String {
        if let url = try? sshURL(name) { return url }
        try run(["repo", "create", name, "--private", "--description", "Notes written in Trope"])
        return try sshURL(name)
    }

    private func sshURL(_ name: String) throws -> String {
        try run(["repo", "view", name, "--json", "sshUrl", "--jq", ".sshUrl"])
    }

    @discardableResult
    private func run(_ arguments: [String]) throws -> String {
        String(decoding: try Git.run(arguments, executable: executable), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "owner/repo" for a GitHub address, the address itself otherwise.
    public static func displayName(of url: String) -> String {
        var name = url
        for prefix in ["git@github.com:", "ssh://git@github.com/", "https://github.com/"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
            if name.hasSuffix(".git") { name.removeLast(4) }
            return name
        }
        return url
    }

    /// The repository's page, for a GitHub address.
    public static func webURL(of url: String) -> URL? {
        let name = displayName(of: url)
        return name == url ? nil : URL(string: "https://github.com/\(name)")
    }
}
#endif
