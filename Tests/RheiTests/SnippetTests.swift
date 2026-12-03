import Testing
@testable import Rhei

struct SnippetTests {
    private func highlightedWords(of snippet: Snippet) -> [String] {
        snippet.matches.map { String(snippet.text[$0]) }
    }

    @Test("a short line is shown whole, with every word of the query marked")
    func shortLine() {
        let snippet = Snippet(line: "Rent a flat in Glasgow", query: "FLAT rent")

        #expect(snippet.text == "Rent a flat in Glasgow")
        #expect(!snippet.isCutAtStart)
        #expect(highlightedWords(of: snippet) == ["Rent", "flat"])
    }

    @Test("a long line starts at a word near its first match")
    func longLine() {
        let longLine = "a very long line that goes on and on about the flat in Edinburgh"

        let snippet = Snippet(line: longLine, query: "flat")

        #expect(snippet.isCutAtStart)
        #expect(snippet.text == "about the flat in Edinburgh")
        #expect(highlightedWords(of: snippet) == ["flat"])
    }

    @Test("accents are ignored, and overlapping matches are marked once")
    func accentsAndOverlaps() {
        let snippet = Snippet(line: "Te envío la declaración", query: "envio env")

        #expect(highlightedWords(of: snippet) == ["envío"])
    }
}
