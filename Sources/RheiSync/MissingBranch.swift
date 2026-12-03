import Foundation

struct MissingBranch: LocalizedError {
    var errorDescription: String? {
        "The connected branch could not be found."
    }
}
