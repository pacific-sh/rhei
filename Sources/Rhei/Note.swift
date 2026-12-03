import Foundation
import Observation
import RheiNote

@MainActor @Observable
final class Note {
    private(set) var text = ""
    private(set) var history = History.empty

    /// Nothing is written before the note has been read: a save before that
    /// would replace the note with an empty one.
    private(set) var isLoaded = false

    let folder: NoteFolder

    init(folder: NoteFolder = .standard) {
        self.folder = folder
    }

    func load() async throws {
        let saved = try await folder.open()

        text = saved.text
        history = saved.history
        isLoaded = true
    }

    func replaceText(with newText: String) {
        text = newText
    }

    func replaceHistory(with newHistory: History) {
        history = newHistory
    }
}
