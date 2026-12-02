import SwiftUI

struct ContentView: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .top) {
                // Always alive, so undo and scroll survive a look at the past.
                NoteEditor(
                    text: model.text,
                    command: model.editorCommand,
                    isActive: model.viewing == nil,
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

                if case .failed(let message) = model.status {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(1)
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            TimelineRail(model: model)
                .frame(width: 40)
        }
        .overlay(alignment: .top) { TopBlur() }
        .overlay(alignment: .top) {
            WindowDragArea()
                .frame(height: 28)
                .padding(.trailing, 40)
        }
        .overlay(alignment: .topLeading) { WindowButtons() }
        .overlay(alignment: .top) {
            if model.isSearchOpen {
                SearchPanel(model: model)
                    .padding(.top, 40)
                    .padding(.leading, 20)
                    .padding(.trailing, 60)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .ignoresSafeArea()
        .frame(minWidth: 420, minHeight: 320)
    }
}

/// A light blur over text that scrolls up to the top edge, fading out downwards.
private struct TopBlur: View {
    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .mask(
                LinearGradient(
                    stops: [.init(color: .black, location: 0.3), .init(color: .clear, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .frame(height: 48)
            .allowsHitTesting(false)
    }
}
