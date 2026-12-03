import Foundation

public struct NoteFolder: Sendable {
    public let root: URL

    private static let historyFileName = "history.json"

    private var noteURL: URL { root.appending(path: "note.txt") }
    private var metadataURL: URL { root.appending(path: ".rhei") }

    public init(root: URL) {
        self.root = root
    }

    public func open() async throws -> (text: String, history: History) {
        try createIfMissing()

        #if os(macOS)
        try await importGitHistoryIfNeverImported()
        #endif

        let text = try readNote()
        let history = History(versions: try readHistory())

        return (text, history)
    }

    public func createIfMissing() throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: metadataURL, withIntermediateDirectories: true)

        let hasNote = fileManager.fileExists(atPath: noteURL.path)

        if !hasNote {
            try Data(Self.welcome.utf8).write(to: noteURL)
        }
    }

    // MARK: Note

    public func readNote() throws -> String {
        try String(contentsOf: noteURL, encoding: .utf8)
    }

    public func writeNote(_ text: String) throws {
        let isAlreadyWritten = (try? readNote()) == text

        guard !isAlreadyWritten else { return }

        try Data(text.utf8).write(to: noteURL, options: .atomic)
    }

    // MARK: History

    public var hasHistory: Bool {
        FileManager.default.fileExists(atPath: metadataURL.appending(path: Self.historyFileName).path)
    }

    public func readHistory() throws -> [Version] {
        try readMetadata([Version].self, from: Self.historyFileName) ?? []
    }

    public func writeHistory(_ versions: [Version]) throws {
        try writeMetadata(versions, to: Self.historyFileName)
    }

    public func appendHistory(_ newVersions: [Version]) throws -> [Version] {
        var versions = try readHistory()
        var knownIDs = Set(versions.map(\.id))
        let unknownVersions = newVersions.filter { knownIDs.insert($0.id).inserted }

        guard !unknownVersions.isEmpty else { return versions }

        versions += unknownVersions
        versions.sort { $0.date < $1.date }
        try writeHistory(versions)

        return versions
    }

    public func saveLocalVersion(_ text: String) async throws -> History {
        let version = Version(id: "local-\(UUID().uuidString)", date: .now, text: text)
        let versions = try appendHistory([version])

        return History(versions: versions)
    }

    // MARK: Metadata

    public func readMetadata<Value: Decodable>(_ type: Value.Type, from fileName: String) throws -> Value? {
        do {
            let json = try Data(contentsOf: metadataURL.appending(path: fileName))

            return try Self.decoder.decode(type, from: json)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    public func writeMetadata(_ value: some Encodable, to fileName: String) throws {
        let json = try Self.encoder.encode(value)

        try json.write(to: metadataURL.appending(path: fileName), options: .atomic)
    }

    public func removeMetadata(_ fileName: String) throws {
        do {
            try FileManager.default.removeItem(at: metadataURL.appending(path: fileName))
        } catch CocoaError.fileNoSuchFile {
            return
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
