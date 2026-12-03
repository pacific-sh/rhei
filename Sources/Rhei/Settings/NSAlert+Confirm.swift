import AppKit

extension NSAlert {
    /// Asks before going on; true when the person chose `action`. A `field`
    /// is shown under the text, with the cursor in it.
    static func confirm(_ title: String, detail: String = "", action: String, field: NSTextField? = nil) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = field
        if let field { alert.window.initialFirstResponder = field }
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// Says that something failed, and why.
    static func report(_ title: String, _ error: any Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
