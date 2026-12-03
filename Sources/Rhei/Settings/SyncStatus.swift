import SwiftUI

/// "Synced 2 minutes ago", "Syncing…", or what went wrong.
struct SyncStatus: View {
    let model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            Group {
                if model.isSyncing {
                    Text("Syncing…")
                } else if let message = model.errorMessage {
                    Text(message).foregroundStyle(.red)
                } else if let date = model.lastSynced {
                    Text("Synced \(date.formatted(.relative(presentation: .named)))")
                        + Text(model.hasUnsentChanges ? " · changes not sent yet" : "")
                } else {
                    Text("Not synced yet")
                }
            }
            .lineLimit(2)
        }
    }
}
