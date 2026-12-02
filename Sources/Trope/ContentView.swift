import SwiftUI
import TropeCore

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
        .background(Color(nsColor: Style.background))
        .ignoresSafeArea()
        .frame(minWidth: 420, minHeight: 320)
        .toolbar {
            // Always something at the leading edge, so the search field stays at the trailing one.
            ToolbarItem(placement: .navigation) { Color.clear.frame(width: 1, height: 1) }
            if let version = model.viewing, model.history.versions.indices.contains(version) {
                ToolbarItem(placement: .navigation) {
                    Text(model.history.versions[version].date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
                        .foregroundStyle(.secondary)
                }
                ToolbarItem(placement: .navigation) {
                    Button("Back to Now") { model.show(version: nil) }
                }
            }
        }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .searchable(text: query, isPresented: searchPresented, placement: .toolbar, prompt: "Search history")
        .searchSuggestions {
            ForEach(model.hits) { hit in
                HStack {
                    Text(hit.text).lineLimit(1)
                    Spacer()
                    Text(date(hit)).foregroundStyle(.secondary)
                }
                .searchCompletion(Self.pick + hit.text)
            }
        }
    }

    /// Marks a picked suggestion, so it can be told apart from typing.
    private static let pick = "\u{2060}"

    private var query: Binding<String> {
        Binding(
            get: { model.query },
            set: { value in
                if value.hasPrefix(Self.pick) {
                    let text = String(value.dropFirst())
                    let hit = model.hits.first { $0.text == text }
                    model.setQuery(text)
                    if let hit { model.open(hit) }
                } else {
                    model.setQuery(value)
                }
            }
        )
    }

    private var searchPresented: Binding<Bool> {
        Binding(get: { model.isSearchOpen }, set: { model.isSearchOpen = $0 })
    }

    /// Nothing for lines in the note now; the day it was written otherwise.
    private func date(_ hit: History.Hit) -> String {
        guard !hit.isCurrent, let first = hit.first else { return "" }
        let date = model.history.versions[first].date
        return Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
            ? date.formatted(.dateTime.day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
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
