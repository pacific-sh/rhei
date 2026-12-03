import Foundation

/// JSON files kept beside the note, in `.rhei/`. Each is written whole.
public struct MetadataStore: Sendable {
    let directory: URL

    public func read<Value: Decodable>(_ type: Value.Type, from fileName: String) throws -> Value? {
        do {
            let json = try Data(contentsOf: directory.appending(path: fileName))

            return try Self.decoder.decode(type, from: json)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    public func write(_ value: some Encodable, to fileName: String) throws {
        let json = try Self.encoder.encode(value)

        try json.write(to: directory.appending(path: fileName), options: .atomic)
    }

    public func remove(_ fileName: String) throws {
        do {
            try FileManager.default.removeItem(at: directory.appending(path: fileName))
        } catch CocoaError.fileNoSuchFile {
            return
        }
    }

    func has(_ fileName: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: fileName).path)
    }

    func createDirectoryIfMissing() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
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
