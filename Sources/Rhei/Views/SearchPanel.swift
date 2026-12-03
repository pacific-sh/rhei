import SwiftUI
import RheiCore

/// ⌘F: searches the note and every earlier version of it. Type, then ↑↓ and
/// Return, or click; Esc or a click outside closes it.
struct SearchPanel: View {
    let model: AppModel
    @FocusState private var isFocused: Bool
    /// The highlighted row, as an index into the hits.
    @State private var selection = 0

    var body: some View {
        ScrollViewReader { scroller in
            VStack(spacing: 0) {
                field(scroller)
                if !model.hits.isEmpty {
                    Divider()
                    results
                } else if !model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Divider()
                    nothingFound
                }
            }
        }
        .frame(maxWidth: 600)
        .foregroundStyle(Color.ink)
        .floating(in: RoundedRectangle(cornerRadius: 10), shadow: true)
        .onAppear { isFocused = true }
    }

    private func field(_ scroller: ScrollViewProxy) -> some View {
        TextField("Search history", text: query)
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .focused($isFocused)
            .onSubmit { open(selection) }
            .onKeyPress(.downArrow) { move(1, scroller); return .handled }
            .onKeyPress(.upArrow) { move(-1, scroller); return .handled }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
    }

    private var query: Binding<String> {
        Binding {
            model.query
        } set: {
            model.setQuery($0)
            selection = 0
        }
    }

    private var results: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(model.hits.enumerated()), id: \.element.id) { index, hit in
                    Row(
                        text: Snippet(line: hit.text, query: model.query).highlighted,
                        date: date(of: hit),
                        isSelected: index == selection
                    )
                    .onHover { if $0 { selection = index } }
                    .onTapGesture { open(index) }
                }
            }
            .padding(6)
            .background(NoBounce())
        }
        // As tall as the results, up to about a dozen rows.
        .frame(height: min(400, CGFloat(model.hits.count) * Row.height + 12))
    }

    private var nothingFound: some View {
        Text("Nothing found")
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
    }

    private func move(_ delta: Int, _ scroller: ScrollViewProxy) {
        guard !model.hits.isEmpty else { return }
        selection = min(model.hits.count - 1, max(0, selection + delta))
        scroller.scrollTo(model.hits[selection].id)
    }

    private func open(_ index: Int) {
        guard model.hits.indices.contains(index) else { return }
        model.open(model.hits[index])
    }

    /// "now" for lines in the note now; the day it was written otherwise.
    private func date(of hit: History.Hit) -> String {
        hit.isCurrent ? "now" : hit.first?.date.dayLabel ?? ""
    }
}

private struct Row: View {
    static let height: CGFloat = 32

    let text: AttributedString
    let date: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(text).lineLimit(1)
            Spacer(minLength: 8)
            Text(date).foregroundStyle(.secondary)
        }
        .font(.system(size: 14))
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 6).fill(isSelected ? Color.primary.opacity(0.08) : .clear))
        .contentShape(Rectangle())
    }
}
