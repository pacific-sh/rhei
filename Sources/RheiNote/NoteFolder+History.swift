import Foundation

extension NoteFolder {
    private static let historyFileName = "history.json"

    public var hasHistory: Bool {
        metadata.has(Self.historyFileName)
    }

    public func readHistory() throws -> [Version] {
        try metadata.read([Version].self, from: Self.historyFileName) ?? []
    }

    public func writeHistory(_ versions: [Version]) throws {
        try metadata.write(versions, to: Self.historyFileName)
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
}
