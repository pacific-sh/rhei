import SwiftUI

struct SyncStatus: View {
    private static let refreshInterval: TimeInterval = 30

    let sync: NoteSync

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.refreshInterval)) { _ in
            status
                .lineLimit(2)
        }
    }

    @ViewBuilder private var status: some View {
        if sync.isSyncing {
            Text("Syncing…")
        } else if let errorMessage = sync.errorMessage {
            Text(errorMessage)
                .foregroundStyle(.red)
        } else if let lastSynced = sync.lastSynced {
            let timeAgo = lastSynced.formatted(.relative(presentation: .named))
            let unsentNote = sync.hasUnsentChanges ? " · changes not sent yet" : ""

            Text("Synced \(timeAgo)") + Text(unsentNote)
        } else {
            Text("Not synced yet")
        }
    }
}
