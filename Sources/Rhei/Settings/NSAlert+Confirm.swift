import AppKit

extension NSAlert {
    static func confirm(
        _ title: String, detail: String = "", action: String, field: NSTextField? = nil
    ) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: action)
        alert.addButton(withTitle: "Cancel")
        alert.accessoryView = field

        if let field {
            alert.window.initialFirstResponder = field
        }

        let hasChosenAction = alert.runModal() == .alertFirstButtonReturn

        return hasChosenAction
    }

    static func report(_ title: String, _ error: any Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription

        alert.runModal()
    }
}
