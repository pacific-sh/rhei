import Foundation
import Observation
import RheiNote

/// What the window shows: the note now or a past version of it, and search
/// over both.
@MainActor @Observable
final class Navigation {
    private(set) var pastVersion: Version?
    private(set) var isSearchOpen = false
    private(set) var searchQuery = ""
    private(set) var editorCommand: EditorCommand?
    private(set) var pastEditorCommand: EditorCommand?

    private let note: Note

    var pastDay: History.Day? {
        pastVersion.flatMap(note.history.day(of:))
    }

    var searchHits: [History.Hit] {
        note.history.search(searchQuery, currentNote: note.text)
    }

    init(note: Note) {
        self.note = note
    }

    func moveToEndOfNote() {
        editorCommand = EditorCommand(.moveToEnd)
    }

    func show(_ version: Version) {
        guard version.id != pastVersion?.id else { return }

        pastVersion = version
        pastEditorCommand = nil
    }

    func returnToNow() {
        guard pastVersion != nil else { return }

        pastVersion = nil
        pastEditorCommand = nil
        editorCommand = EditorCommand(.focus)
    }

    @discardableResult
    func handleEscape() -> Bool {
        if isSearchOpen {
            closeSearch()

            return true
        }

        if pastVersion != nil {
            returnToNow()

            return true
        }

        return false
    }

    func openSearch() {
        searchQuery = ""
        isSearchOpen = true
    }

    func closeSearch() {
        isSearchOpen = false

        if pastVersion == nil {
            editorCommand = EditorCommand(.focus)
        }
    }

    func search(for query: String) {
        searchQuery = query
    }

    func open(_ hit: History.Hit) {
        isSearchOpen = false

        if hit.isInCurrentNote {
            returnToNow()

            if let selectLine = EditorCommand.selecting(hit.text, in: note.text) {
                editorCommand = selectLine
            }
        } else if let firstVersion = hit.firstVersion {
            show(firstVersion)
            pastEditorCommand = .selecting(hit.text, in: firstVersion.text)
        }
    }
}
