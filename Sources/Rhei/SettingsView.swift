import SwiftUI
import RheiCore

/// ⌘, : GitHub account, repository and sync status; how often to sync;
/// appearance.
struct SettingsView: View {
    let model: AppModel
    @AppStorage(AppModel.intervalKey) private var hours = AppModel.defaultInterval
    @AppStorage(Appearance.key) private var appearance = Appearance.system

    @State private var handlingAccount = false
    private static let newRepository = "\u{0}new"

    var body: some View {
        Form {
            // GitHub and sync are one thing: a repository, how often, and where it stands.
            Section("Sync") {
                if let account = model.github.login {
                    LabeledContent("GitHub") {
                        HStack(spacing: 10) {
                            Text(account)
                            Button("Log Out") { perform("Couldn’t log out") { try await model.logOut() } }
                        }
                    }
                    Picker("Repository", selection: repository) {
                        if model.remote == nil {
                            Text("Choose…").tag(String?.none)
                        }
                        if let remote = model.remote, !model.github.repositories.contains(where: { $0.fullName == remote }) {
                            Text(remote).tag(Optional(remote))
                        }
                        ForEach(model.github.repositories) { repository in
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
                        Button("Log In…", action: logIn)
                    }
                }
            }
            .disabled(handlingAccount || !model.isLoaded)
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
        .task(id: model.github.login) {
            do { try await model.github.loadRepositories() }
            catch { if !Task.isCancelled { report("Couldn’t load repositories", error) } }
        }
        .onChange(of: hours) { model.restartInterval() }
        .onChange(of: appearance) { Appearance.apply(appearance) }
    }

    private var repository: Binding<String?> {
        Binding(
            get: { model.remote },
            set: { name in
                if name == Self.newRepository {
                    createRepository()
                } else if let chosen = model.github.repositories.first(where: { $0.fullName == name }) {
                    choose(chosen)
                }
            }
        )
    }

    private func logIn() {
        perform("Couldn’t log in to GitHub") {
            let code = try await DeviceLogin.start()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.userCode, forType: .string)
            guard confirm("Log in with GitHub", detail: "Enter this code on GitHub (it’s copied):\n\n\(code.userCode)", action: "Open GitHub") else { return }
            NSWorkspace.shared.open(code.verificationURL)
            try await model.github.signIn(with: code)
            NSApp.activate()
        }
    }

    private func choose(_ repository: GitHubAPI.Repository) {
        guard repository.fullName != model.remote else { return }
        if let remote = model.remote {
            let detail = "If it already has a note, that note replaces this one here. The history of \(remote) stays in the timeline."
            guard confirm("Sync with \(repository.fullName) instead?", detail: detail, action: "Switch") else { return }
        }
        perform("Couldn’t connect to \(repository.fullName)") { try await model.choose(repository) }
    }

    private func createRepository() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        field.stringValue = "notes"
        guard confirm("New private repository", action: "Create", field: field) else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        perform("Couldn’t set up the private repository") { try await model.createRepository(name) }
    }

    private func perform(_ title: String, _ action: @escaping @MainActor () async throws -> Void) {
        guard !handlingAccount else { return }
        handlingAccount = true
        Task {
            defer { handlingAccount = false }
            do { try await action() }
            catch { report(title, error) }
        }
    }

    private func confirm(_ title: String, detail: String = "", action: String, field: NSTextField? = nil) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = field
        if let field { alert.window.initialFirstResponder = field }
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func report(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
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
