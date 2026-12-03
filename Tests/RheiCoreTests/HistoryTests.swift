import Foundation
import Testing
@testable import RheiCore

struct HistoryTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// Versions `v0`, `v1`, … saved in November 2026 on the given days and hours.
    private func history(_ versions: [(day: Int, hour: Int, text: String)]) throws -> History {
        let versions = try versions.enumerated().map { index, version in
            let components = DateComponents(year: 2026, month: 11, day: version.day, hour: version.hour)
            return Version(id: "v\(index)", date: try #require(calendar.date(from: components)), text: version.text)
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
        #expect(history.days.map(\.last.id) == ["v1", "v2"])
        #expect(history.day(of: history.versions[0])?.last.id == "v1")
        #expect(history.day(of: history.versions[2])?.last.id == "v2")
    }

    @Test("search finds lines now and lines long gone")
    func searchFindsPresentAndPastLines() throws {
        let history = try history([
            (14, 9, "rent a flat in Glasgow"),
            (20, 9, "rent a flat in Edinburgh"),
            (25, 9, "flat: talk to the landlord"),
        ])
        let hits = history.search("FLAT", current: "flat: talk to the landlord\n\nnew flat idea")
        #expect(hits.map(\.text) == [
            "flat: talk to the landlord", "new flat idea", "rent a flat in Edinburgh", "rent a flat in Glasgow",
        ])
        #expect(hits[0].isCurrent && hits[0].first?.id == "v2")
        #expect(hits[1].isCurrent && hits[1].first == nil)
        #expect(!hits[3].isCurrent && hits[3].first?.id == "v0")
    }

    @Test("search needs every word, ignoring case and accents")
    func searchNeedsEveryWord() throws {
        let history = try history([(14, 9, "Te envío la declaración\n\nwrite more")])
        #expect(history.search("envio declaracion", current: "").map(\.text) == ["Te envío la declaración"])
        #expect(history.search("envio write", current: "").isEmpty)
        #expect(history.search("   ", current: "anything").isEmpty)
    }

    @Test("a line that lived for an hour is still found")
    func searchFindsShortLivedLine() throws {
        let history = try history([
            (14, 9, "a"),
            (14, 10, "a\n\nletter draft"),
            (14, 11, "a"),
        ])
        let hit = try #require(history.search("letter", current: "a").first)
        #expect(hit.first?.id == "v1" && !hit.isCurrent)
    }

    @Test("windows line endings split like unix ones")
    func linesSplitOnAnyLineEnding() {
        #expect(Lines.split("a\r\nb\n\nc").map(String.init) == ["a", "b", "", "c"])
    }
}
