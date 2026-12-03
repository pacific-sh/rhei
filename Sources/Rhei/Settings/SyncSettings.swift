import RheiGitHub
import SwiftUI

struct SyncSettings: View {
    private static let syncHoursChoices = [1, 3, 6, 12, 24]

    let model: AppModel

    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours
    @State private var isAccountActionRunning = false

    var body: some View {
        let isLoggedIn = model.github.login != nil
        let isConnected = model.connectedRepository != nil

        Section("Sync") {
            account

            if isLoggedIn {
                RepositoryPicker(model: model, perform: perform)
            }

            if isLoggedIn, isConnected {
                schedule
            }
        }
        .disabled(isAccountActionRunning || !model.isLoaded)
    }

    private var account: some View {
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
        .task(id: model.github.login) {
            await loadRepositories()
        }
    }

    @ViewBuilder private var schedule: some View {
        Picker("Every", selection: $syncHours) {
            ForEach(Self.syncHoursChoices, id: \.self) { hours in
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

    private func loadRepositories() async {
        do {
            try await model.github.loadRepositories()
        } catch {
            guard !Task.isCancelled else { return }

            NSAlert.report("Couldn’t load repositories", error)
        }
    }

    private func logIn() {
        perform("Couldn’t log in to GitHub") {
            let code = try await DeviceLogin.start()
            copyToPasteboard(code.userCode)

            let instructions = "Enter this code on GitHub (it’s copied):\n\n\(code.userCode)"

            guard NSAlert.confirm("Log in with GitHub", detail: instructions, action: "Open GitHub") else { return }

            NSWorkspace.shared.open(code.verificationURL)
            try await model.github.signIn(with: code)
            NSApp.activate()
        }
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func perform(_ failureTitle: String, _ accountAction: @escaping @MainActor () async throws -> Void) {
        guard !isAccountActionRunning else { return }

        isAccountActionRunning = true

        Task {
            defer { isAccountActionRunning = false }

            do {
                try await accountAction()
            } catch {
                NSAlert.report(failureTitle, error)
            }
        }
    }
}
