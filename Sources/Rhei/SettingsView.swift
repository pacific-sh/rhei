import SwiftUI
import RheiCore

struct SettingsView: View {
    let model: AppModel
    let intervalChanged: (Int) -> Void

    @AppStorage(AppDelegate.intervalKey) private var hours = AppDelegate.defaultInterval
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @State private var handlingAccount = false

    private enum RepositoryChoice: Hashable {
        case none
        case repository(String)
        case create
    }

    var body: some View {
        Form {
            Section("Sync") {
                accountRow
                if model.github.login != nil { repositoryPicker }
                if model.github.login != nil, model.remote != nil { syncControls }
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
            do {
                try await model.github.loadRepositories()
            } catch {
                if !Task.isCancelled { report("Couldn’t load repositories", error) }
            }
        }
        .onChange(of: hours) { intervalChanged(hours) }
        .onChange(of: appearance) { Appearance.apply(appearance) }
    }

    private var accountRow: some View {
        LabeledContent("GitHub") {
            if let login = model.github.login {
                HStack(spacing: 10) {
                    Text(login)
                    Button("Log Out") {
                        perform("Couldn’t log out", model.logOut)
                    }
                }
            } else {
                Button("Log In…", action: logIn)
            }
        }
    }

    private var repositoryPicker: some View {
        let selection = Binding<RepositoryChoice>(
            get: { model.remote.map { .repository($0) } ?? .none },
            set: { choice in select(choice) }
        )
        return Picker("Repository", selection: selection) {
            if let current = model.remote {
                if !model.github.repositories.contains(where: { $0.fullName == current }) {
                    Text(current).tag(RepositoryChoice.repository(current))
                }
            } else {
                Text("Choose…").tag(RepositoryChoice.none)
            }
            ForEach(model.github.repositories) { repository in
                Text(repository.fullName).tag(RepositoryChoice.repository(repository.fullName))
            }
            Divider()
            Text("New Repository…").tag(RepositoryChoice.create)
        }
    }

    private func select(_ choice: RepositoryChoice) {
        switch choice {
        case .none: break
        case .create: createRepository()
        case .repository(let name):
            if let repository = model.github.repositories.first(where: { $0.fullName == name }) {
                choose(repository)
            }
        }
    }

    @ViewBuilder private var syncControls: some View {
        Picker("Every", selection: $hours) {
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

    private func logIn() {
        perform("Couldn’t log in to GitHub") {
            let code = try await DeviceLogin.start()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.userCode, forType: .string)
            let instructions = "Enter this code on GitHub (it’s copied):\n\n\(code.userCode)"
            guard confirm("Log in with GitHub", detail: instructions, action: "Open GitHub") else { return }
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
