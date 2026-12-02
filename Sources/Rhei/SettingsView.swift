import SwiftUI
import RheiCore

/// ⌘, : GitHub account, repository and sync status; how often to sync;
/// appearance.
struct SettingsView: View {
    let model: AppModel
    @AppStorage(AppModel.intervalKey) private var hours = AppModel.defaultInterval
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    private static let newRepository = "\u{0}new"

    var body: some View {
        Form {
            // GitHub and sync are one thing: a repository, how often, and where it stands.
            Section("Sync") {
                if let account = model.account {
                    LabeledContent("GitHub") {
                        HStack(spacing: 10) {
                            Text(account)
                            Button("Log Out") { model.logOut() }
                        }
                    }
                    Picker("Repository", selection: repository) {
                        if model.remote == nil {
                            Text("Choose…").tag(String?.none)
                        }
                        if let remote = model.remote, !model.repositories.contains(where: { $0.fullName == remote }) {
                            Text(remote).tag(Optional(remote))
                        }
                        ForEach(model.repositories) { repository in
                            Text(repository.fullName).tag(Optional(repository.fullName))
                        }
                        Divider()
                        Text("New Repository…").tag(Optional(Self.newRepository))
                    }
                    if model.remote != nil {
                        Picker("Every", selection: $hours) {
                            ForEach([1, 3, 6, 12, 24], id: \.self) { Text($0 == 1 ? "hour" : "\($0) hours").tag($0) }
                        }
                        LabeledContent {
                            Button("Sync Now") { model.saveNow() }
                                .disabled(model.isSyncing)
                        } label: {
                            SyncStatus(model: model)
                        }
                    }
                } else {
                    LabeledContent("GitHub") {
                        Button("Log In…") { model.logIn() }
                    }
                }
            }
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    Text("System").tag(Appearance.system)
                    Text("Light").tag(Appearance.light)
                    Text("Dark").tag(Appearance.dark)
                }
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: model.account) { await model.loadRepositories() }
        .onChange(of: hours) { model.restartInterval() }
        .onChange(of: appearance) { Appearance.apply(appearance) }
    }

    private var repository: Binding<String?> {
        Binding(
            get: { model.remote },
            set: { name in
                if name == Self.newRepository {
                    model.createRepository()
                } else if let chosen = model.repositories.first(where: { $0.fullName == name }) {
                    model.choose(chosen)
                }
            }
        )
    }
}

/// "Synced 2 minutes ago", "Syncing…", or what went wrong.
private struct SyncStatus: View {
    let model: AppModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            Group {
                if model.isSyncing {
                    Text("Syncing…")
                } else if case .failed(let message) = model.status {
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
