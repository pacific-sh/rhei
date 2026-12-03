import Foundation

/// Something an editor should do once: put the cursor somewhere, or take focus.
struct EditorCommand: Equatable {
    enum Action: Equatable {
        case end
        case select(NSRange)
        case focus
    }

    let id = UUID()
    let action: Action

    init(_ action: Action) {
        self.action = action
    }

    /// Selects the first place `line` appears in `text`; nil when it does not.
    static func select(_ line: String, in text: String) -> EditorCommand? {
        text.range(of: line).map { EditorCommand(.select(NSRange($0, in: text))) }
    }
}
