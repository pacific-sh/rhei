import Foundation

public struct NoteFolder: Sendable {
    public let root: URL

    public var metadata: MetadataStore {
        MetadataStore(directory: root.appending(path: ".rhei"))
    }

    private var noteURL: URL { root.appending(path: "note.txt") }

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
        try metadata.createDirectoryIfMissing()

        let hasNote = FileManager.default.fileExists(atPath: noteURL.path)

        if !hasNote {
            try Data(Self.welcome.utf8).write(to: noteURL)
        }
    }

    public func readNote() throws -> String {
        try String(contentsOf: noteURL, encoding: .utf8)
    }

    public func writeNote(_ text: String) throws {
        let isAlreadyWritten = (try? readNote()) == text

        guard !isAlreadyWritten else { return }

        try Data(text.utf8).write(to: noteURL, options: .atomic)
    }
}
