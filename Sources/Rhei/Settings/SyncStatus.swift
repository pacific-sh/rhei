import SwiftUI

struct SyncStatus: View {
    private static let refreshInterval: TimeInterval = 30

    let model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.refreshInterval)) { _ in
            status
                .lineLimit(2)
        }
    }

    @ViewBuilder private var status: some View {
        if model.isSyncing {
            Text("Syncing…")
        } else if let errorMessage = model.errorMessage {
            Text(errorMessage)
                .foregroundStyle(.red)
        } else if let lastSynced = model.lastSynced {
            let timeAgo = lastSynced.formatted(.relative(presentation: .named))
            let unsentNote = model.hasUnsentChanges ? " · changes not sent yet" : ""

            Text("Synced \(timeAgo)") + Text(unsentNote)
        } else {
            Text("Not synced yet")
        }
    }
}
