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

    public var noteURL: URL { root.appending(path: "note.txt") }
    private var metaURL: URL { root.appending(path: ".rhei") }
    private var historyURL: URL { metaURL.appending(path: "history.json") }
    private var stateURL: URL { metaURL.appending(path: "sync.json") }

    /// A new folder starts with `welcome` as its note.
    public func prepare() throws {
        let files = FileManager.default
        // Under the app's first name, Trope, this was `.trope`.
        let earlier = root.appending(path: ".trope")
        if !files.fileExists(atPath: metaURL.path), files.fileExists(atPath: earlier.path) {
            try files.moveItem(at: earlier, to: metaURL)
        }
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

    /// Adds versions not already there, keeping date order.
    @discardableResult
    public func appendHistory(_ new: [Version]) throws -> [Version] {
        var versions = try readHistory()
        let known = Set(versions.map(\.id))
        let added = new.filter { !known.contains($0.id) }
        guard !added.isEmpty else { return versions }
        versions += added
        versions.sort { $0.date < $1.date }
        try writeHistory(versions)
        return versions
    }

    // MARK: Sync state

    public func readState() -> SyncState? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? Self.decoder.decode(SyncState.self, from: data)
    }

    public func writeState(_ state: SyncState?) throws {
        guard let state else {
            try? FileManager.default.removeItem(at: stateURL)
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

/// Where this device stands with the repository: the last version both
/// sides agreed on, which every merge starts from.
public struct SyncState: Codable, Sendable, Equatable {
    /// "owner/name".
    public var repository: String
    public var branch: String
    /// The commit, file and text last pulled or pushed; nil before the first.
    public var baseCommit: String?
    public var baseBlob: String?
    public var baseText: String
    /// Lets an unchanged repository answer "not modified" for free.
    public var etag: String?
    /// When this device last sent or received a version.
    public var lastSynced: Date?
    /// Who commits from this device.
    public var authorName: String
    public var authorEmail: String

    public init(
        repository: String, branch: String, authorName: String = "Rhei", authorEmail: String = "rhei@localhost",
        baseCommit: String? = nil, baseBlob: String? = nil, baseText: String = "", etag: String? = nil
    ) {
        self.repository = repository
        self.branch = branch
        self.authorName = authorName
        self.authorEmail = authorEmail
        self.baseCommit = baseCommit
        self.baseBlob = baseBlob
        self.baseText = baseText
        self.etag = etag
    }
}

extension Version: Codable {
    enum CodingKeys: String, CodingKey { case id, date, text }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(String.self, forKey: .id),
            date: try container.decode(Date.self, forKey: .date),
            text: try container.decode(String.self, forKey: .text)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(date, forKey: .date)
        try container.encode(text, forKey: .text)
    }
}
