import RheiGitHub
import SwiftUI

struct SyncSettings: View {
    private static let syncHoursChoices = [1, 3, 6, 12, 24]

    let sync: NoteSync

    @AppStorage(Preferences.syncHours) private var syncHours = Preferences.defaultSyncHours
    @State private var isAccountActionRunning = false
    @State private var loginCode: DeviceLogin.Code?
    @State private var failure: String?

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
            } else if sync.isChangingRepository {
                SyncStatus(sync: sync)
            }

            if let failure {
                Text(failure)
                    .foregroundStyle(.red)
            }
        }
        .disabled(isAccountActionRunning || !sync.isNoteLoaded)
    }

    private var account: some View {
        LabeledContent {
            HStack(spacing: 10) {
                if let login = sync.github.login {
                    Text(login)

                    Button("Log Out") {
                        perform("Couldn’t log out", sync.logOut)
                    }
                } else if let loginCode {
                    Text(loginCode.userCode)
                        .monospaced()

                    Button("Open GitHub") {
                        finishLogIn(with: loginCode)
                    }
                } else {
                    Button("Log In…", action: startLogIn)
                }
            }
        } label: {
            Text("GitHub")

            if loginCode != nil {
                Text("Enter this code on GitHub. It’s copied.")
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
            try await sync.loadRepositories()
        } catch {
            guard !Task.isCancelled else { return }

            report("Couldn’t load repositories", error)
        }
    }

    private func startLogIn() {
        perform("Couldn’t log in to GitHub") {
            let code = try await DeviceLogin.start()
            copyToPasteboard(code.userCode)

            loginCode = code
        }
    }

    private func finishLogIn(with code: DeviceLogin.Code) {
        perform("Couldn’t log in to GitHub") {
            defer { loginCode = nil }

            NSWorkspace.shared.open(code.verificationURL)
            try await sync.logIn(with: code)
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
        failure = nil

        Task {
            defer { isAccountActionRunning = false }

            do {
                try await accountAction()
            } catch {
                report(failureTitle, error)
            }
        }
    }

    private func report(_ failureTitle: String, _ error: any Error) {
        failure = "\(failureTitle). \(error.localizedDescription)"
    }
}
