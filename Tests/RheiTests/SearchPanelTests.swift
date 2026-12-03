import SwiftUI
import Testing
@testable import Rhei

@MainActor
struct SearchPanelTests {
    @Test("the panel fits the narrowest window")
    func fitsMinimumWindow() {
        let controller = NSHostingController(rootView: SearchPanel(model: AppModel()))
        // The 420 pt window reserves 20 pt on each side.
        let size = controller.sizeThatFits(in: CGSize(width: 380, height: 600))
        #expect(size.width <= 380)
        #expect(size.width > 0)
    }
}

struct SnippetTests {
    private func marked(_ snippet: Snippet) -> [String] {
        snippet.matches.map { String(snippet.text[$0]) }
    }

    @Test("a short line is shown whole, with every word of the query marked")
    func shortLine() {
        let snippet = Snippet(line: "Rent a flat in Glasgow", query: "FLAT rent")
        #expect(snippet.text == "Rent a flat in Glasgow")
        #expect(!snippet.isCut)
        #expect(marked(snippet) == ["Rent", "flat"])
    }

    @Test("a long line starts at a word near its first match")
    func longLine() {
        let line = "a very long line that goes on and on about the flat in Edinburgh"
        let snippet = Snippet(line: line, query: "flat")
        #expect(snippet.isCut)
        #expect(snippet.text == "about the flat in Edinburgh")
        #expect(marked(snippet) == ["flat"])
    }

    @Test("accents are ignored, and overlapping matches are marked once")
    func accentsAndOverlaps() {
        let snippet = Snippet(line: "Te envío la declaración", query: "envio env")
        #expect(marked(snippet) == ["envío"])
    }
}
