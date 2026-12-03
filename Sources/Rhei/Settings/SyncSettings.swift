import RheiGitHub
import SwiftUI

struct SyncSettings: View {
    private static let syncHoursChoices = [1, 3, 6, 12, 24]

    let store: NoteStore

    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours
    @State private var isAccountActionRunning = false

    var body: some View {
        let isLoggedIn = store.github.login != nil
        let isConnected = store.connectedRepository != nil

        Section("Sync") {
            account

            if isLoggedIn {
                RepositoryPicker(store: store, perform: perform)
            }

            if isLoggedIn, isConnected {
                schedule
            }
        }
        .disabled(isAccountActionRunning || !store.isNoteLoaded)
    }

    private var account: some View {
        LabeledContent("GitHub") {
            if let login = store.github.login {
                HStack(spacing: 10) {
                    Text(login)

                    Button("Log Out") {
                        perform("Couldn’t log out", store.logOut)
                    }
                }
            } else {
                Button("Log In…", action: logIn)
            }
        }
        .task(id: store.github.login) {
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
            Button("Sync Now") { store.saveNow() }
                .disabled(store.isSyncing)
        } label: {
            SyncStatus(store: store)
        }
    }

    private func loadRepositories() async {
        do {
            try await store.github.loadRepositories()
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
            try await store.github.signIn(with: code)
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
