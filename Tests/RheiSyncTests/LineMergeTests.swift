import Testing
@testable import RheiSync

struct LineMergeTests {
    @Test("lines added on both devices are both kept")
    func bothAdditionsKept() {
        let merged = LineMerge.merge(base: "a\n\nb", ours: "a\n\nb\n\nmac", theirs: "a\n\nb\n\nphone")

        #expect(merged.contains("mac") && merged.contains("phone"))
        #expect(merged.hasPrefix("a\n\nb"))
    }

    @Test("a line done on one device stays done")
    func deletionWins() {
        let merged = LineMerge.merge(
            base: "buy milk\n\ncall mom\n\nrent flat",
            ours: "buy milk\n\nrent flat",
            theirs: "buy milk\n\ncall mom\n\nrent flat\n\nnew idea"
        )

        #expect(merged == "buy milk\n\nrent flat\n\nnew idea")
    }

    @Test("the same line changed differently keeps both")
    func clashKeepsBoth() {
        let merged = LineMerge.merge(
            base: "a\nflat in glasgow\nb",
            ours: "a\nflat in glasgow!\nb",
            theirs: "a\nflat in edinburgh\nb"
        )

        #expect(merged == "a\nflat in glasgow!\nflat in edinburgh\nb")
    }

    @Test("the same change on both devices appears once")
    func sameChangeOnce() {
        #expect(LineMerge.merge(base: "a", ours: "a\nb", theirs: "a\nb") == "a\nb")
    }

    @Test("one side unchanged takes the other")
    func oneSided() {
        #expect(LineMerge.merge(base: "a", ours: "a", theirs: "z") == "z")
        #expect(LineMerge.merge(base: "a", ours: "z", theirs: "a") == "z")
    }

    @Test("lines deleted on different devices are both gone")
    func independentDeletions() {
        #expect(LineMerge.merge(base: "milk\nbread", ours: "bread", theirs: "milk") == "")
    }

    @Test("neighbouring lines changed on different devices don't clash")
    func adjacentReplacements() {
        #expect(LineMerge.merge(base: "milk\nbread", ours: "tea\nbread", theirs: "milk\nrice") == "tea\nrice")
    }

    @Test("repeated lines in a clash keep their order")
    func repeatedLinesKeepOrder() {
        let merged = LineMerge.merge(base: "start", ours: "start\na\nb", theirs: "start\nx\na\na")
        let mergedLines = merged.components(separatedBy: "\n")

        #expect(mergedLines.filter { $0 == "a" }.count == 2)
        #expect(merged.contains("x\na"))
    }
}
