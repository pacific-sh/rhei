import RheiGitHub
import SwiftUI

/// GitHub and sync are one thing: an account, a repository, how often, and
/// where it stands.
struct SyncSettings: View {
    let model: AppModel
    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours
    /// Logging in or out, or changing repository.
    @State private var isBusy = false

    var body: some View {
        Section("Sync") {
            account
            if model.github.login != nil {
                RepositoryPicker(model: model, perform: perform)
                if model.repository != nil { schedule }
            }
        }
        .disabled(isBusy || !model.isLoaded)
    }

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
        .task(id: model.github.login) {
            do { try await model.github.loadRepositories() }
            catch { if !Task.isCancelled { NSAlert.report("Couldn’t load repositories", error) } }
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

    private func logIn() {
        perform("Couldn’t log in to GitHub") {
            let code = try await DeviceLogin.start()
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code.userCode, forType: .string)
            let detail = "Enter this code on GitHub (it’s copied):\n\n\(code.userCode)"
            guard NSAlert.confirm("Log in with GitHub", detail: detail, action: "Open GitHub") else { return }
            NSWorkspace.shared.open(code.verificationURL)
            try await model.github.signIn(with: code)
            NSApp.activate()
        }
    }

    /// One account action at a time; a failure is shown under `failure`.
    private func perform(_ failure: String, _ action: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do { try await action() }
            catch { NSAlert.report(failure, error) }
        }
    }
}
