import RheiGitHub
import SwiftUI

struct SyncSettings: View {
    private static let syncHoursChoices = [1, 3, 6, 12, 24]

    let sync: NoteSync

    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours
    @State private var isAccountActionRunning = false

    var body: some View {
        let isLoggedIn = sync.github.login != nil
        let isConnected = sync.connectedRepository != nil

        Section("Sync") {
            account

            if isLoggedIn {
                RepositoryPicker(sync: sync, perform: perform)
            }

            if isLoggedIn, isConnected {
                schedule
            }
        }
        .disabled(isAccountActionRunning || !sync.isNoteLoaded)
    }

    private var account: some View {
        LabeledContent("GitHub") {
            if let login = sync.github.login {
                HStack(spacing: 10) {
                    Text(login)

                    Button("Log Out") {
                        perform("Couldn’t log out", sync.logOut)
                    }
                }
            } else {
                Button("Log In…", action: logIn)
            }
        }
        .task(id: sync.github.login) {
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
            Button("Sync Now") { sync.saveNow() }
                .disabled(sync.isSyncing)
        } label: {
            SyncStatus(sync: sync)
        }
    }

    private func loadRepositories() async {
        do {
            try await sync.github.loadRepositories()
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
            try await sync.github.signIn(with: code)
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
