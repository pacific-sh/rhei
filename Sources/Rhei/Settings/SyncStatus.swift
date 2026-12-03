import SwiftUI

struct SyncStatus: View {
    private static let refreshInterval: TimeInterval = 30

    let store: NoteStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.refreshInterval)) { _ in
            status
                .lineLimit(2)
        }
    }

    @ViewBuilder private var status: some View {
        if store.isSyncing {
            Text("Syncing…")
        } else if let errorMessage = store.errorMessage {
            Text(errorMessage)
                .foregroundStyle(.red)
        } else if let lastSynced = store.lastSynced {
            let timeAgo = lastSynced.formatted(.relative(presentation: .named))
            let unsentNote = store.hasUnsentChanges ? " · changes not sent yet" : ""

            Text("Synced \(timeAgo)") + Text(unsentNote)
        } else {
            Text("Not synced yet")
        }
    }
}
