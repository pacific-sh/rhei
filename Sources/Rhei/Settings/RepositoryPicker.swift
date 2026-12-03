import RheiGitHub
import SwiftUI

struct RepositoryPicker: View {
    typealias Perform = (_ failureTitle: String, _ accountAction: @escaping @MainActor () async throws -> Void) -> Void

    private enum Choice: Hashable {
        case none
        case named(String)
        case new
    }

    let model: AppModel
    let perform: Perform

    var body: some View {
        Picker("Repository", selection: choice) {
            if let connectedRepository = model.connectedRepository {
                let isMissingFromList = !model.github.repositories.contains { $0.fullName == connectedRepository }

                if isMissingFromList {
                    Text(connectedRepository).tag(Choice.named(connectedRepository))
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

    /// The menu always shows the connected repository; picking another row
    /// acts on it.
    private var choice: Binding<Choice> {
        Binding {
            model.connectedRepository.map(Choice.named) ?? .none
        } set: { pickedChoice in
            switch pickedChoice {
            case .none:
                break

            case .named(let name):
                if let repository = model.github.repositories.first(where: { $0.fullName == name }) {
                    connect(to: repository)
                }

            case .new:
                createRepository()
            }
        }
    }

    private func connect(to repository: GitHubAPI.Repository) {
        guard repository.fullName != model.connectedRepository else { return }

        if let connectedRepository = model.connectedRepository {
            let consequences = """
                If it already has a note, that note replaces this one here. \
                The history of \(connectedRepository) stays in the timeline.
                """

            let hasAgreedToSwitch = NSAlert.confirm(
                "Sync with \(repository.fullName) instead?", detail: consequences, action: "Switch"
            )

            guard hasAgreedToSwitch else { return }
        }

        perform("Couldn’t connect to \(repository.fullName)") {
            try await model.connect(to: repository)
        }
    }

    private func createRepository() {
        let nameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        nameField.stringValue = "notes"

        guard NSAlert.confirm("New private repository", action: "Create", field: nameField) else { return }

        let name = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty else { return }

        perform("Couldn’t set up the private repository") {
            try await model.createRepositoryAndConnect(named: name)
        }
    }
}
