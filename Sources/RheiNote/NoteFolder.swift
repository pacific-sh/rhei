import Foundation

/// Where a device keeps the note: `note.txt`, plus `.rhei/` with every
/// version for the timeline and search, and whatever else belongs beside the
/// note, such as where sync stands.
///
/// The same layout on the Mac (`~/Rhei`) and the iPhone (the app's
/// documents), so both run the same code.
public struct NoteFolder: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    private var noteURL: URL { root.appending(path: "note.txt") }
    private var metadataURL: URL { root.appending(path: ".rhei") }
    private static let historyFile = "history.json"

    /// The note and its history, as a device needs them at launch. Async, so
    /// that years of versions are read and indexed off the caller's actor.
    public func open() async throws -> (text: String, history: History) {
        try prepare()
        #if os(macOS)
        try await importGitHistory()
        #endif
        return (try readNote(), History(versions: try readHistory()))
    }

    /// A new folder starts with `welcome` as its note.
    public func prepare() throws {
        let files = FileManager.default
        try files.createDirectory(at: metadataURL, withIntermediateDirectories: true)
        if !files.fileExists(atPath: noteURL.path) {
            try Data(Self.welcome.utf8).write(to: noteURL)
        }
    }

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
        FileManager.default.fileExists(atPath: metadataURL.appending(path: Self.historyFile).path)
    }

    /// Every version, oldest first.
    public func readHistory() throws -> [Version] {
        try readMetadata([Version].self, from: Self.historyFile) ?? []
    }

    public func writeHistory(_ versions: [Version]) throws {
        try writeMetadata(versions, to: Self.historyFile)
    }

    /// Adds versions not already there, keeping date order. Returns every version.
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

    /// Saves the note as a version made on this device, not yet in any
    /// repository, and returns the history with it. Async like `open`.
    public func saveLocalVersion(_ text: String) async throws -> History {
        let version = Version(id: "local-\(UUID().uuidString)", date: .now, text: text)
        return History(versions: try appendHistory([version]))
    }

    // MARK: Metadata

    // JSON files in `.rhei/`, written whole. Other modules keep theirs here
    // too, so everything about the note travels with its folder.

    /// nil when the file is not there.
    public func readMetadata<T: Decodable>(_ type: T.Type, from file: String) throws -> T? {
        do {
            return try Self.decoder.decode(type, from: Data(contentsOf: metadataURL.appending(path: file)))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    public func writeMetadata(_ value: some Encodable, to file: String) throws {
        try Self.encoder.encode(value).write(to: metadataURL.appending(path: file), options: .atomic)
    }

    public func removeMetadata(_ file: String) throws {
        do {
            try FileManager.default.removeItem(at: metadataURL.appending(path: file))
        } catch CocoaError.fileNoSuchFile {
            // Already gone.
        }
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
