import RheiNote
import SwiftUI
import Testing
@testable import Rhei

@MainActor
struct SearchPanelTests {
    @Test("the panel fits the narrowest window")
    func fitsMinimumWindow() {
        let narrowestWindowWidth: CGFloat = 420
        let panelSideMargin: CGFloat = 20
        let widthLeftForPanel = narrowestWindowWidth - 2 * panelSideMargin
        let unusedFolder = NoteFolder(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        let navigation = Navigation(note: Note(folder: unusedFolder))
        let panel = NSHostingController(rootView: SearchPanel(navigation: navigation))

        let panelSize = panel.sizeThatFits(in: CGSize(width: widthLeftForPanel, height: 600))

        #expect(panelSize.width <= widthLeftForPanel)
        #expect(panelSize.width > 0)
    }
}
