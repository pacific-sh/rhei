import Observation

/// Save, pull, switching repositories and signing out run one at a time, in
/// the order they were asked for.
@MainActor @Observable
final class SyncQueue {
    private var tail: Task<Void, any Error>?
    @ObservationIgnored private var sequence = 0
    /// The last operation is a save that has not started.
    @ObservationIgnored private var isSavePending = false

    var isBusy: Bool { tail != nil }

    /// A save asked for while another is still waiting its turn becomes that
    /// one. A save that has started cannot be shared: typing may continue
    /// while it runs.
    @discardableResult
    func submit(save: Bool = false, _ work: @escaping @MainActor () async throws -> Void) -> Task<Void, any Error> {
        if save, isSavePending, let tail { return tail }
        let previous = tail
        sequence += 1
        let ticket = sequence
        isSavePending = save

        let next = Task {
            _ = await previous?.result
            // Nothing was submitted after this one: it is still the last.
            if ticket == sequence { isSavePending = false }
            defer { if ticket == sequence { tail = nil } }
            try await work()
        }
        tail = next
        return next
    }
}
