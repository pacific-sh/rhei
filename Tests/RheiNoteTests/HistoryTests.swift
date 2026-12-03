import Foundation
import Testing
@testable import RheiNote

struct HistoryTests {
    private typealias SavedNote = (day: Int, hour: Int, text: String)

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt

        return calendar
    }()

    /// Versions `v0`, `v1`, … saved in November 2026.
    private func history(_ savedNotes: [SavedNote]) throws -> History {
        let versions = try savedNotes.enumerated().map { index, savedNote in
            let savedAt = DateComponents(year: 2026, month: 11, day: savedNote.day, hour: savedNote.hour)
            let date = try #require(calendar.date(from: savedAt))

            return Version(id: "v\(index)", date: date, text: savedNote.text)
        }

        return History(versions: versions, calendar: calendar)
    }

    @Test("versions are grouped by day, and a day shows its evening")
    func daysShowTheirEvening() throws {
        let history = try history([
            (14, 9, "flat in glasgow"),
            (14, 18, "flat in glasgow\n\ncandies for lisa"),
            (16, 10, "candies for lisa\n\nfind a handyman"),
        ])

        let morningOfThe14th = history.versions[0]
        let the16th = history.versions[2]

        #expect(history.days.map(\.lastVersion.id) == ["v1", "v2"])
        #expect(history.day(of: morningOfThe14th)?.lastVersion.id == "v1")
        #expect(history.day(of: the16th)?.lastVersion.id == "v2")
    }

    @Test("search finds lines now and lines long gone")
    func searchFindsPresentAndPastLines() throws {
        let history = try history([
            (14, 9, "rent a flat in Glasgow"),
            (20, 9, "rent a flat in Edinburgh"),
            (25, 9, "flat: talk to the landlord"),
        ])

        let hits = history.search("FLAT", currentNote: "flat: talk to the landlord\n\nnew flat idea")
        let savedAndCurrent = hits[0]
        let neverSaved = hits[1]
        let longGone = hits[3]

        #expect(hits.map(\.text) == [
            "flat: talk to the landlord", "new flat idea", "rent a flat in Edinburgh", "rent a flat in Glasgow",
        ])
        #expect(savedAndCurrent.isInCurrentNote && savedAndCurrent.firstVersion?.id == "v2")
        #expect(neverSaved.isInCurrentNote && neverSaved.firstVersion == nil)
        #expect(!longGone.isInCurrentNote && longGone.firstVersion?.id == "v0")
    }

    @Test("search needs every word, ignoring case and accents")
    func searchNeedsEveryWord() throws {
        let history = try history([(14, 9, "Te envío la declaración\n\nwrite more")])

        #expect(history.search("envio declaracion", currentNote: "").map(\.text) == ["Te envío la declaración"])
        #expect(history.search("envio write", currentNote: "").isEmpty)
        #expect(history.search("   ", currentNote: "anything").isEmpty)
    }

    @Test("a line that lived for an hour is still found")
    func searchFindsShortLivedLine() throws {
        let history = try history([
            (14, 9, "a"),
            (14, 10, "a\n\nletter draft"),
            (14, 11, "a"),
        ])

        let hit = try #require(history.search("letter", currentNote: "a").first)

        #expect(hit.firstVersion?.id == "v1")
        #expect(!hit.isInCurrentNote)
    }
}
