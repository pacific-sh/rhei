import SwiftUI

struct ContentView: View {
    private static let timelineWidth: CGFloat = 40

    let note: Note
    let store: NoteStore
    let navigation: Navigation

    var body: some View {
        let isShowingNow = navigation.pastVersion == nil
        let isEditable = note.isLoaded && !store.isChangingRepository && isShowingNow

        ZStack(alignment: .top) {
            // Stays alive under a past version, so undo and scroll survive the look back.
            NoteEditor(
                text: note.text,
                command: navigation.editorCommand,
                isEditable: isEditable,
                onChange: store.noteChanged(to:)
            )
            .opacity(isShowingNow ? 1 : 0)
            .allowsHitTesting(isShowingNow)

            if let pastVersion = navigation.pastVersion {
                NoteEditor(text: pastVersion.text, command: navigation.pastEditorCommand)
            }
        }
        .overlay(alignment: .trailing) {
            TimelineRail(note: note, navigation: navigation)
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
                BackToNow(action: navigation.returnToNow)
                    .padding(16)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let errorMessage = store.errorMessage {
                errorLine(errorMessage)
            }
        }
        .overlay(alignment: .top) {
            if navigation.isSearchOpen {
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
                .onTapGesture(perform: navigation.closeSearch)

            SearchPanel(navigation: navigation)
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
