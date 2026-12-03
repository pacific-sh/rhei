import RheiNote
import SwiftUI
import Testing
@testable import Rhei

@MainActor
struct SearchPanelTests {
    @Test("the panel fits the narrowest window")
    func fitsMinimumWindow() {
        let nowhere = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let controller = NSHostingController(rootView: SearchPanel(model: AppModel(folder: nowhere)))
        // The 420 pt window reserves 20 pt on each side.
        let size = controller.sizeThatFits(in: CGSize(width: 380, height: 600))
        #expect(size.width <= 380)
        #expect(size.width > 0)
    }
}
