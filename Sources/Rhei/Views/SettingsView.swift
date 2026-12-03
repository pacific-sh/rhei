import SwiftUI
import RheiCore

/// ⌘, : GitHub account, repository and sync status; how often to sync;
/// appearance.
struct SettingsView: View {
    let model: AppModel
    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours
    @AppStorage(Preferences.appearance) private var appearance = Appearance.system
    /// Logging in or out, or changing repository.
    @State private var isBusy = false

    var body: some View {
        Form {
            // GitHub and sync are one thing: a repository, how often, and where it stands.
            Section("Sync") {
                account
                if model.github.login != nil {
                    repositoryPicker
                    if model.repository != nil { schedule }
                }
            }
            .disabled(isBusy || !model.isLoaded)

            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    ForEach(Appearance.allCases) { Text($0.title).tag($0) }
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
        .onChange(of: appearance) { appearance.apply() }
    }

    // MARK: Sync

    private var account: some View {
        LabeledContent("GitHub") {
            if let login = model.github.login {
                HStack(spacing: 10) {
                    Text(login)
                    Button("Log Out") { perform("Couldn’t log out") { try await model.logOut() } }
                }
            } else {
                Button("Log In…", action: logIn)
            }
        }
    }

    /// How often the note is sent, and where sync stands.
    @ViewBuilder private var schedule: some View {
        Picker("Every", selection: $syncHours) {
            ForEach([1, 3, 6, 12, 24], id: \.self) { hours in
                Text(hours == 1 ? "hour" : "\(hours) hours").tag(hours)
            }
        }
        LabeledContent {
            Button("Sync Now") { model.saveNow() }
                .disabled(model.isSyncing)
        } label: {
            SyncStatus(model: model)
        }
    }

    // MARK: Repository

    /// A row of the repository menu.
    private enum RepositoryChoice: Hashable {
        case none
        case named(String)
        case new
    }

    private var repositoryPicker: some View {
        Picker("Repository", selection: repositoryChoice) {
            if let connected = model.repository {
                // Connected to one the list does not have.
                if !model.github.repositories.contains(where: { $0.fullName == connected }) {
                    Text(connected).tag(RepositoryChoice.named(connected))
                }
            } else {
                Text("Choose…").tag(RepositoryChoice.none)
            }
            ForEach(model.github.repositories) { repository in
                Text(repository.fullName).tag(RepositoryChoice.named(repository.fullName))
            }
            Divider()
            Text("New Repository…").tag(RepositoryChoice.new)
        }
    }

    /// The menu shows the connected repository; picking another row starts
    /// connecting to it, or making a new one.
    private var repositoryChoice: Binding<RepositoryChoice> {
        Binding {
            model.repository.map(RepositoryChoice.named) ?? .none
        } set: { choice in
            switch choice {
            case .none:
                break
            case .named(let name):
                if let repository = model.github.repositories.first(where: { $0.fullName == name }) {
                    choose(repository)
                }
            case .new:
                createRepository()
            }
        }
    }

    private func choose(_ repository: GitHubAPI.Repository) {
        guard repository.fullName != model.repository else { return }
        if let connected = model.repository {
            let detail = """
                If it already has a note, that note replaces this one here. \
                The history of \(connected) stays in the timeline.
                """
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

    // MARK: Account

    private func logIn() {
        perform("Couldn’t log in to GitHub") {
            let code = try await DeviceLogin.start()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.userCode, forType: .string)
            let detail = "Enter this code on GitHub (it’s copied):\n\n\(code.userCode)"
            guard confirm("Log in with GitHub", detail: detail, action: "Open GitHub") else { return }
            NSWorkspace.shared.open(code.verificationURL)
            try await model.github.signIn(with: code)
            NSApp.activate()
        }
    }

    /// One account action at a time; a failure is shown under `title`.
    private func perform(_ title: String, _ action: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do { try await action() }
            catch { report(title, error) }
        }
    }

    // MARK: Alerts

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

    private func report(_ title: String, _ error: any Error) {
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
