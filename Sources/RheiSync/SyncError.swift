import Foundation

enum SyncError: LocalizedError {
    case alreadyRunning
    case missingBranch

    var errorDescription: String? {
        switch self {
        case .alreadyRunning: "Another sync is in progress."
        case .missingBranch: "The connected branch could not be found."
        }
    }
}
