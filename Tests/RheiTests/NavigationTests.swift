import Foundation
import RheiNote
import Testing
@testable import Rhei

/// A class, so that the folder is removed when a test ends.
@MainActor
final class NavigationTests {
    private let folder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))

    deinit {
        try? FileManager.default.removeItem(at: folder.root)
    }

    /// The note once held "call mom", which is done by now.
    private func noteAndNavigation() async throws -> (note: Note, navigation: Navigation) {
        try folder.createIfMissing()
        try folder.writeNote("buy milk\nrent flat")
        try folder.writeHistory([
            Version(id: "first", date: Date(timeIntervalSince1970: 0), text: "buy milk\ncall mom"),
            Version(id: "second", date: Date(timeIntervalSince1970: 200_000), text: "buy milk\nrent flat"),
        ])

        let note = Note(folder: folder)
        try await note.load()

        return (note, Navigation(note: note))
    }

    @Test("Esc closes search first, then returns to now, then is left to the editor")
    func escapeLeavesOneThingAtATime() async throws {
        let (note, navigation) = try await noteAndNavigation()
        navigation.show(note.history.versions[0])
        navigation.openSearch()

        let closedSearch = navigation.handleEscape()
        let isStillInPast = navigation.pastVersion != nil
        let returnedToNow = navigation.handleEscape()
        let hadNothingLeftToClose = !navigation.handleEscape()

        #expect(closedSearch && !navigation.isSearchOpen)
        #expect(isStillInPast)
        #expect(returnedToNow && navigation.pastVersion == nil)
        #expect(hadNothingLeftToClose)
    }

    @Test("search follows the note as it is typed")
    func searchFollowsNote() async throws {
        let (note, navigation) = try await noteAndNavigation()
        navigation.openSearch()
        navigation.search(for: "bike")

        let hitsBeforeTyping = navigation.searchHits
        note.replaceText(with: "buy milk\nrent flat\nfix the bike")

        #expect(hitsBeforeTyping.isEmpty)
        #expect(navigation.searchHits.map(\.text) == ["fix the bike"])
    }

    @Test("opening a line that is long gone shows the version it first appeared in, with the line selected")
    func openingPastLine() async throws {
        let (_, navigation) = try await noteAndNavigation()
        navigation.openSearch()
        navigation.search(for: "mom")
        let lineLongGone = try #require(navigation.searchHits.first)

        navigation.open(lineLongGone)

        #expect(!navigation.isSearchOpen)
        #expect(navigation.pastVersion?.id == "first")
        #expect(navigation.pastEditorCommand?.action == .select(NSRange(location: 9, length: 8)))
    }

    @Test("opening a line that is in the note returns to now and selects it")
    func openingCurrentLine() async throws {
        let (note, navigation) = try await noteAndNavigation()
        navigation.show(note.history.versions[0])
        navigation.openSearch()
        navigation.search(for: "flat")
        let lineInNote = try #require(navigation.searchHits.first)

        navigation.open(lineInNote)

        #expect(navigation.pastVersion == nil)
        #expect(navigation.editorCommand?.action == .select(NSRange(location: 9, length: 9)))
    }
}
