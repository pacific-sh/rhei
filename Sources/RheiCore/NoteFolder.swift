import Foundation

/// Where a device keeps the note: `note.txt`, plus `.rhei/` with every
/// version for the timeline and search, and where sync stands.
///
/// The same layout on the Mac (`~/Rhei`) and the iPhone (the app's
/// documents), so both run the same sync code.
public struct NoteFolder: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    private var noteURL: URL { root.appending(path: "note.txt") }
    private var metaURL: URL { root.appending(path: ".rhei") }
    private var historyURL: URL { metaURL.appending(path: "history.json") }
    private var stateURL: URL { metaURL.appending(path: "sync.json") }

    public func open() async throws -> (text: String, history: History) {
        try prepare()
        #if os(macOS)
        if !hasHistory, let gitRepository {
            try writeHistory(gitRepository.versions())
        }
        #endif
        return (try readNote(), History(versions: try readHistory()))
    }

    #if os(macOS)
    public var gitRepository: GitRepository? {
        guard FileManager.default.fileExists(atPath: root.appending(path: ".git").path) else { return nil }
        return GitRepository(root: root)
    }
    #endif

    /// A new folder starts with `welcome` as its note.
    public func prepare() throws {
        let files = FileManager.default
        try files.createDirectory(at: metaURL, withIntermediateDirectories: true)
        if !files.fileExists(atPath: noteURL.path) {
            try Data(Self.welcome.utf8).write(to: noteURL)
        }
    }

    /// The first note: how Rhei works, in the same short lines it is for.
    public static let welcome = """
    No one steps in the same river twice. This note is the river.

    Writing
    - One line at a time. New things go at the bottom.
    - Done with something? Delete the line.

    Timeline
    - Point at the right edge to see the days.
    - Click a day to read the note as it was. Esc comes back.
    - Nothing you delete is lost: every day is kept.

    Search
    - ⌘F searches everything you ever wrote, even lines deleted long ago.

    Sync
    - ⌘, connects a private GitHub repository.
    - The note is sent at launch, on quit, on ⌘S and every few hours.

    Delete all of this, and begin.

    """

    // MARK: Note

    public func readNote() throws -> String {
        try String(contentsOf: noteURL, encoding: .utf8)
    }

    public func writeNote(_ text: String) throws {
        if (try? readNote()) == text { return }
        try Data(text.utf8).write(to: noteURL, options: .atomic)
    }

    // MARK: History

    public var hasHistory: Bool {
        FileManager.default.fileExists(atPath: historyURL.path)
    }

    /// Every version, oldest first.
    public func readHistory() throws -> [Version] {
        guard hasHistory else { return [] }
        return try Self.decoder.decode([Version].self, from: Data(contentsOf: historyURL))
    }

    public func writeHistory(_ versions: [Version]) throws {
        try Self.encoder.encode(versions).write(to: historyURL, options: .atomic)
    }

    public func saveLocalVersion(_ text: String) async throws -> History {
        let version = Version(id: "local-\(UUID().uuidString)", date: .now, text: text)
        return History(versions: try appendHistory([version]))
    }

    /// Adds versions not already there, keeping date order.
    @discardableResult
    public func appendHistory(_ new: [Version]) throws -> [Version] {
        var versions = try readHistory()
        var known = Set(versions.map(\.id))
        let added = new.filter { known.insert($0.id).inserted }
        guard !added.isEmpty else { return versions }
        versions += added
        versions.sort { $0.date < $1.date }
        try writeHistory(versions)
        return versions
    }

    // MARK: Sync state

    public func readState() -> SyncState? {
        try? loadState()
    }

    public func loadState() throws -> SyncState? {
        do {
            return try Self.decoder.decode(SyncState.self, from: Data(contentsOf: stateURL))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    public func writeState(_ state: SyncState?) throws {
        guard let state else {
            do { try FileManager.default.removeItem(at: stateURL) }
            catch CocoaError.fileNoSuchFile { return }
            return
        }
        try Self.encoder.encode(state).write(to: stateURL, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
