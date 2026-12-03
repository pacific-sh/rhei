import Testing
@testable import RheiNote

struct LinesTests {
    @Test("windows line endings split like unix ones")
    func splitOnAnyLineEnding() {
        #expect(Lines.split("a\r\nb\n\nc").map(String.init) == ["a", "b", "", "c"])
    }

    @Test("a line is known by its text without the space around it, and a blank line by nothing")
    func keyIgnoresSurroundingSpace() {
        #expect(Lines.key("  buy milk \t") == "buy milk")
        #expect(Lines.key("   ") == nil)
        #expect(Lines.keys("a\n\n a \nb") == ["a", "b"])
    }
}
