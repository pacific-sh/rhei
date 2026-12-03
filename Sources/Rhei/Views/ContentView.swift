import SwiftUI

struct ContentView: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ZStack(alignment: .top) {
            // Always alive, so undo and scroll survive a look at the past.
            NoteEditor(
                text: model.text,
                command: model.editorCommand,
                isActive: model.isLoaded && !model.isChangingRepository && model.viewing == nil,
                onChange: model.edited
            )
            .opacity(model.viewing == nil ? 1 : 0)
            .allowsHitTesting(model.viewing == nil)

            if let version = model.viewing, model.history.versions.indices.contains(version) {
                NoteEditor(
                    text: model.history.versions[version].text,
                    command: model.pastCommand,
                    isActive: false,
                    onChange: { _ in }
                )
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
            if model.viewing != nil {
                BackToNow { model.show(version: nil) }
                    .padding(16)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if case .failed(let message) = model.status {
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
        .background(Color(nsColor: Style.background))
        .ignoresSafeArea()
        .frame(minWidth: 420, minHeight: 320)
        #if DEBUG
        .onChange(of: model.debugOpenSettings) { if model.debugOpenSettings { openSettings() } }
        #endif
    }
}

/// Text fades out as it scrolls to the top or bottom edge. As tall as the
/// editor's margins, so text at rest is never faded.
private struct EdgeFade: View {
    let edge: VerticalEdge

    var body: some View {
        let background = Color(nsColor: Style.background)
        LinearGradient(
            colors: [background, background.opacity(0)],
            startPoint: edge == .top ? .top : .bottom,
            endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: Style.topMargin)
        .allowsHitTesting(false)
    }
}

/// On a past day, a way back to the note as it is now (Esc does the same).
private struct BackToNow: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text("Back to now")
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: hovering ? Style.text : .secondaryLabelColor))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color(nsColor: Style.panel)))
                .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
