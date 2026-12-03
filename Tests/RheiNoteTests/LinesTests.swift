import Testing
@testable import RheiNote

struct LinesTests {
    @Test("windows line endings split like unix ones")
    func splitOnAnyLineEnding() {
        let lines = Lines.split("a\r\nb\n\nc").map(String.init)

        #expect(lines == ["a", "b", "", "c"])
    }

    @Test("a line is known by its text without the space around it, and a blank line by nothing")
    func identityIgnoresSurroundingSpace() {
        #expect(Lines.identity(of: "  buy milk \t") == "buy milk")
        #expect(Lines.identity(of: "   ") == nil)
        #expect(Lines.identities(in: "a\n\n a \nb") == ["a", "b"])
    }
}
