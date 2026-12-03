import SwiftUI

struct ContentView: View {
    let model: AppModel

    var body: some View {
        ZStack(alignment: .top) {
            // Always alive, so undo and scroll survive a look at the past.
            NoteEditor(
                text: model.text,
                command: model.editorCommand,
                isEditable: model.isEditable,
                onChange: model.edited
            )
            .opacity(model.past == nil ? 1 : 0)
            .allowsHitTesting(model.past == nil)

            if let past = model.past {
                NoteEditor(text: past.text, command: model.pastCommand)
            }
        }
        // Over the right edge rather than beside the text, so the text and
        // search are centred in the window.
        .overlay(alignment: .trailing) {
            TimelineRail(model: model)
                .frame(width: 40)
        }
        // Text and timeline both fade out at the top and bottom edges.
        .overlay(alignment: .top) { EdgeFade(edge: .top) }
        .overlay(alignment: .bottom) { EdgeFade(edge: .bottom) }
        .overlay(alignment: .bottom) {
            if model.past != nil {
                BackToNow { model.show(nil) }
                    .padding(16)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if let message = model.errorMessage {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .padding(8)
            }
        }
        .overlay(alignment: .top) {
            if model.isSearchOpen {
                ZStack(alignment: .top) {
                    // A click anywhere else closes search.
                    Color.black.opacity(0.001)
                        .onTapGesture { model.escape() }
                    SearchPanel(model: model)
                        .padding(.top, 40)
                        .padding(.horizontal, 20)
                }
            }
        }
        .background(Color.page)
        .ignoresSafeArea()
        .frame(minWidth: 420, minHeight: 320)
    }
}
