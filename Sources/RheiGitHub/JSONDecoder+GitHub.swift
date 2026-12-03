import Foundation

extension JSONDecoder {
    /// GitHub's JSON: snake_case keys and ISO 8601 dates.
    static let github: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
