import RheiGitHub
import SwiftUI

struct RepositoryPicker: View {
    typealias Perform = (_ failureTitle: String, _ accountAction: @escaping @MainActor () async throws -> Void) -> Void

    private enum Choice: Hashable {
        case none
        case named(String)
        case new
    }

    let sync: NoteSync
    let perform: Perform

    @State private var repositoryToSwitchTo: GitHubAPI.Repository?
    @State private var isNamingNewRepository = false
    @State private var newRepositoryName = "notes"

    var body: some View {
        Picker("Repository", selection: choice) {
            if let connectedRepository = sync.connectedRepository {
                let isMissingFromList = !sync.github.repositories.contains { $0.fullName == connectedRepository }

                if isMissingFromList {
                    Text(connectedRepository).tag(Choice.named(connectedRepository))
                }
            } else {
                Text("Choose…").tag(Choice.none)
            }

            ForEach(sync.github.repositories) { repository in
                Text(repository.fullName).tag(Choice.named(repository.fullName))
            }

            Divider()

            Text("New Repository…").tag(Choice.new)
        }
        .alert(
            "Sync with \(repositoryToSwitchTo?.fullName ?? "") instead?",
            isPresented: isAskingToSwitch,
            presenting: repositoryToSwitchTo
        ) { repository in
            Button("Switch") { connect(to: repository) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(consequencesOfSwitching)
        }
        .alert("New private repository", isPresented: $isNamingNewRepository) {
            TextField("Name", text: $newRepositoryName)

            Button("Create", action: createRepository)
            Button("Cancel", role: .cancel) {}
        }
    }

    /// The menu always shows the connected repository; picking another row
    /// acts on it.
    private var choice: Binding<Choice> {
        Binding {
            sync.connectedRepository.map(Choice.named) ?? .none
        } set: { pickedChoice in
            switch pickedChoice {
            case .none:
                break

            case .named(let name):
                if let repository = sync.github.repositories.first(where: { $0.fullName == name }) {
                    pick(repository)
                }

            case .new:
                isNamingNewRepository = true
            }
        }
    }

    private var isAskingToSwitch: Binding<Bool> {
        Binding {
            repositoryToSwitchTo != nil
        } set: { isAsking in
            if !isAsking {
                repositoryToSwitchTo = nil
            }
        }
    }

    private var consequencesOfSwitching: String {
        """
        If it already has a note, that note replaces this one here. \
        The history of \(sync.connectedRepository ?? "") stays in the timeline.
        """
    }

    private func pick(_ repository: GitHubAPI.Repository) {
        guard repository.fullName != sync.connectedRepository else { return }

        let isAlreadyConnectedElsewhere = sync.connectedRepository != nil

        if isAlreadyConnectedElsewhere {
            repositoryToSwitchTo = repository
        } else {
            connect(to: repository)
        }
    }

    private func connect(to repository: GitHubAPI.Repository) {
        perform("Couldn’t connect to \(repository.fullName)") {
            try await sync.connect(to: repository)
        }
    }

    private func createRepository() {
        let name = newRepositoryName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty else { return }

        perform("Couldn’t set up the private repository") {
            try await sync.createRepositoryAndConnect(named: name)
        }
    }
}
