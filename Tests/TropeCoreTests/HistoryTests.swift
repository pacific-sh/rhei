import Foundation
import Testing
@testable import TropeCore

struct HistoryTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()

    func date(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    func history(_ versions: [(Int, Int, String)]) -> History {
        History(
            versions: versions.enumerated().map { Version(id: "v\($0.offset)", date: date($0.element.0, $0.element.1), text: $0.element.2) },
            calendar: calendar
        )
    }

    @Test("versions are grouped by day, and a day shows its evening") func versionsAreGroupedByDayAnd() {
        let history = history([
            (14, 9, "flat in glasgow"),
            (14, 18, "flat in glasgow\n\ncandies for lisa"),
            (16, 10, "candies for lisa\n\nfind a handyman"),
        ])
        #expect(history.days.count == 2)
        #expect(history.days[0].edits == 2)
        #expect(history.versions[history.days[0].last].text == "flat in glasgow\n\ncandies for lisa")
        #expect(history.day(ofVersion: 2) == 1)
    }

    @Test("a past line is new that day, or gone since") func aPastLineIsNewThat() {
        let history = history([
            (14, 9, "flat in glasgow\n\ncandies for lisa"),
            (16, 10, "candies for lisa\n\nfind a handyman"),
        ])
        let lines = history.lines(atVersion: 1, current: "find a handyman\n\nwrite more!")
        #expect(lines.map(\.text) == ["candies for lisa", "", "find a handyman"])
        #expect(lines.map(\.isNew) == [false, false, true])
        #expect(lines.map(\.isGone) == [true, false, false])
        #expect(lines[1].isBlank)
    }

    @Test("search finds lines now and lines long gone") func searchFindsLinesNowAndLines() {
        let history = history([
            (14, 9, "rent a flat in Glasgow"),
            (20, 9, "rent a flat in Edinburgh"),
            (25, 9, "flat: talk to the landlord"),
        ])
        let hits = history.search("FLAT", current: "flat: talk to the landlord\n\nnew flat idea")
        #expect(hits.map(\.text) == [
            "flat: talk to the landlord", "new flat idea", "rent a flat in Edinburgh", "rent a flat in Glasgow",
        ])
        #expect(hits[0].isCurrent && hits[0].first == 2)
        #expect(hits[1].isCurrent && hits[1].first == nil)
        #expect(!hits[3].isCurrent && hits[3].first == 0 && hits[3].last == 0)
        #expect(history.days(of: hits) == [0, 1, 2])
    }

    @Test("search needs every word, ignoring case and accents") func searchNeedsEveryWordIgnoringCase() {
        let history = history([(14, 9, "Te envío la declaración\n\nwrite more")])
        #expect(history.search("envio declaracion", current: "").map(\.text) == ["Te envío la declaración"])
        #expect(history.search("envio write", current: "").isEmpty)
        #expect(history.search("   ", current: "anything").isEmpty)
    }

    @Test("a line that lived for an hour is still found") func aLineThatLivedForAn() {
        let history = history([
            (14, 9, "a"),
            (14, 10, "a\n\nletter draft"),
            (14, 11, "a"),
        ])
        let hit = try! #require(history.search("letter", current: "a").first)
        #expect(hit.first == 1 && hit.last == 1)
    }

    @Test("one step back skips days that look like now") func oneStepBackSkipsDaysThat() {
        let history = history([
            (14, 9, "a"),
            (16, 9, "a\n\nb"),
        ])
        #expect(history.latestDay(differingFrom: "a\n\nb") == 0)
        #expect(history.latestDay(differingFrom: "c") == 1)
    }

    @Test("windows line endings split like unix ones") func windowsLineEndingsSplitLikeUnix() {
        #expect(Lines.split("a\r\nb\n\nc").map(String.init) == ["a", "b", "", "c"])
    }
}
