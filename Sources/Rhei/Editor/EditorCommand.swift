import Foundation

struct EditorCommand: Equatable {
    enum Action: Equatable {
        case moveToEnd
        case select(NSRange)
        case focus
    }

    /// Two commands with the same action differ, so each of them runs once.
    let id = UUID()
    let action: Action

    init(_ action: Action) {
        self.action = action
    }

    static func selecting(_ line: String, in text: String) -> EditorCommand? {
        guard let lineRange = text.range(of: line) else { return nil }

        return EditorCommand(.select(NSRange(lineRange, in: text)))
    }
}
