import Observation

/// Save, pull, switch and sign-out share a queue. Only adjacent saves that
/// haven't started yet can share a result: typing may continue during a save.
@MainActor @Observable
final class SyncQueue {
    private var tail: Task<Void, any Error>?
    @ObservationIgnored private var sequence = 0
    @ObservationIgnored private var savePending = false

    var isBusy: Bool { tail != nil }

    @discardableResult
    func submit(save: Bool = false, _ work: @escaping @MainActor () async throws -> Void) -> Task<Void, any Error> {
        if save, savePending, let tail { return tail }
        let previous = tail
        sequence += 1
        let ticket = sequence
        savePending = save

        let next = Task {
            _ = await previous?.result
            if ticket == sequence { savePending = false }
            defer { if ticket == sequence { tail = nil } }
            try await work()
        }
        tail = next
        return next
    }
}
