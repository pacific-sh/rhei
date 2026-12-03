import RheiGitHub
import SwiftUI

/// The repository the note syncs with: one of the account's, or a new one.
struct RepositoryPicker: View {
    let model: AppModel
    /// Runs an account action and shows `failure` when it throws.
    let perform: (_ failure: String, _ action: @escaping @MainActor () async throws -> Void) -> Void

    /// A row of the menu.
    private enum Choice: Hashable {
        case none
        case named(String)
        case new
    }

    var body: some View {
        Picker("Repository", selection: choice) {
            if let connected = model.repository {
                // Connected to one the list does not have.
                if !model.github.repositories.contains(where: { $0.fullName == connected }) {
                    Text(connected).tag(Choice.named(connected))
                }
            } else {
                Text("Choose…").tag(Choice.none)
            }
            ForEach(model.github.repositories) { repository in
                Text(repository.fullName).tag(Choice.named(repository.fullName))
            }
            Divider()
            Text("New Repository…").tag(Choice.new)
        }
    }

    /// The menu shows the connected repository; picking another row starts
    /// connecting to it, or making a new one.
    private var choice: Binding<Choice> {
        Binding {
            model.repository.map(Choice.named) ?? .none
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
            let title = "Sync with \(repository.fullName) instead?"
            guard NSAlert.confirm(title, detail: detail, action: "Switch") else { return }
        }
        perform("Couldn’t connect to \(repository.fullName)") { try await model.choose(repository) }
    }

    private func createRepository() {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        field.stringValue = "notes"
        guard NSAlert.confirm("New private repository", action: "Create", field: field) else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        perform("Couldn’t set up the private repository") { try await model.createRepository(name) }
    }
}
