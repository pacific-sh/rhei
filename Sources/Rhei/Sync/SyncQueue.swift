import Observation

@MainActor @Observable
final class SyncQueue {
    private var lastOperation: Task<Void, any Error>?
    @ObservationIgnored private var lastRequestID = 0
    @ObservationIgnored private var isSaveQueued = false

    var isBusy: Bool { lastOperation != nil }

    /// Repeated saves share the last request until it starts reading the
    /// draft. Once it has, typing may continue, so the next save is its own.
    @discardableResult
    func enqueue(
        coalescingSaves: Bool = false, _ work: @escaping @MainActor () async throws -> Void
    ) -> Task<Void, any Error> {
        if coalescingSaves, isSaveQueued, let lastOperation {
            return lastOperation
        }

        let previousOperation = lastOperation
        lastRequestID += 1
        let requestID = lastRequestID
        isSaveQueued = coalescingSaves

        let operation = Task {
            _ = await previousOperation?.result

            let isStillLastRequest = requestID == lastRequestID

            if isStillLastRequest {
                isSaveQueued = false
            }

            defer {
                if requestID == lastRequestID {
                    lastOperation = nil
                }
            }

            try await work()
        }

        lastOperation = operation

        return operation
    }
}
