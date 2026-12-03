import Observation

/// Save, pull, switching repositories and signing out run one at a time, in
/// the order they were asked for.
@MainActor @Observable
final class SyncQueue {
    private var lastOperation: Task<Void, any Error>?
    @ObservationIgnored private var lastRequestID = 0
    /// The last operation is a save that has not started.
    @ObservationIgnored private var isSaveQueued = false

    var isBusy: Bool { lastOperation != nil }

    /// Repeated saves share the last request until it starts reading the
    /// draft. Once it has, typing may continue, so the next save is its own.
    @discardableResult
    func enqueue(
        coalescingSaves: Bool = false, _ work: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, any Error> {
        if coalescingSaves, isSaveQueued, let lastOperation { return lastOperation }
        let previous = lastOperation
        lastRequestID += 1
        let requestID = lastRequestID
        isSaveQueued = coalescingSaves

        let operation = Task {
            _ = await previous?.result
            if requestID == lastRequestID { isSaveQueued = false }
            defer { if requestID == lastRequestID { lastOperation = nil } }
            try await work()
        }
        lastOperation = operation
        return operation
    }
}
