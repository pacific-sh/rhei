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
                    isActive: model.isLoaded && model.viewing == nil,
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
            // Inside the text column, so the rail's date label stays on top.
            .overlay(alignment: .top) { EdgeFade(edge: .top) }
            .overlay(alignment: .bottom) { EdgeFade(edge: .bottom) }
            .overlay(alignment: .bottom) {
                if let version = model.viewing {
                    BackToNow(date: model.history.versions[version].date) { model.show(version: nil) }
                        .padding(16)
                }
            }
            TimelineRail(model: model)
                .frame(width: 40)
        }
        .overlay(alignment: .bottomLeading) {
            if case .failed(let message) = model.status {
                Text(message)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .padding(8)
            }
        }
        .overlay(alignment: .top) {
            if model.isSearchOpen {
                SearchPanel(model: model)
                    .padding(.top, 40)
                    .padding(.leading, 20)
                    .padding(.trailing, 60)
            }
        }
        .background(Color(nsColor: Style.background))
        .ignoresSafeArea()
        .frame(minWidth: 420, minHeight: 320)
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

/// On a past day: which day it is, and a way back to the note as it is now
/// (Esc does the same).
private struct BackToNow: View {
    let date: Date
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(Color(nsColor: hovering ? Style.text : .secondaryLabelColor))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color(nsColor: Style.panel)))
            .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Back to now (Esc)")
    }
}
