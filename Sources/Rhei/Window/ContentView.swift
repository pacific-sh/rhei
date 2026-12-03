import SwiftUI

struct ContentView: View {
    private static let timelineWidth: CGFloat = 40

    let model: AppModel

    var body: some View {
        let isShowingNow = model.pastVersion == nil

        ZStack(alignment: .top) {
            // Stays alive under a past version, so undo and scroll survive the look back.
            NoteEditor(
                text: model.text,
                command: model.editorCommand,
                isEditable: model.isEditable,
                onChange: model.noteChanged(to:)
            )
            .opacity(isShowingNow ? 1 : 0)
            .allowsHitTesting(isShowingNow)

            if let pastVersion = model.pastVersion {
                NoteEditor(text: pastVersion.text, command: model.pastEditorCommand)
            }
        }
        .overlay(alignment: .trailing) {
            TimelineRail(model: model)
                .frame(width: Self.timelineWidth)
        }
        .overlay(alignment: .top) {
            EdgeFade(edge: .top)
        }
        .overlay(alignment: .bottom) {
            EdgeFade(edge: .bottom)
        }
        .overlay(alignment: .bottom) {
            if !isShowingNow {
                BackToNow(action: model.returnToNow)
                    .padding(16)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let errorMessage = model.errorMessage {
                errorLine(errorMessage)
            }
        }
        .overlay(alignment: .top) {
            if model.isSearchOpen {
                searchOverNote
            }
        }
        .background(Color.page)
        .ignoresSafeArea()
        .frame(minWidth: 420, minHeight: 320)
    }

    private var searchOverNote: some View {
        ZStack(alignment: .top) {
            clickOutsideCatcher
                .onTapGesture(perform: model.closeSearch)

            SearchPanel(model: model)
                .padding(.top, 40)
                .padding(.horizontal, 20)
        }
    }

    /// A fully clear colour would let clicks through.
    private var clickOutsideCatcher: some View {
        Color.black.opacity(0.001)
    }

    private func errorLine(_ message: String) -> some View {
        Text(message)
            .font(.system(size: 12))
            .foregroundStyle(.red)
            .lineLimit(1)
            .padding(8)
    }
}
