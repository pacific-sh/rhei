import SwiftUI
import RheiCore

/// ⌘F: searches the note and every earlier version of it. Type, then ↑↓ and
/// Return, or click; Esc or a click outside closes it.
struct SearchPanel: View {
    let model: AppModel
    @FocusState private var focused: Bool
    @State private var selection = 0
    private static let rowHeight: CGFloat = 32

    var body: some View {
        ScrollViewReader { scroller in
            panel(scroller)
        }
    }

    private func panel(_ scroller: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            TextField("Search history", text: Binding(
                get: { model.query },
                set: { model.setQuery($0); selection = 0 }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .focused($focused)
            .onSubmit { open(selection) }
            .onKeyPress(.downArrow) { move(1, scroller: scroller); return .handled }
            .onKeyPress(.upArrow) { move(-1, scroller: scroller); return .handled }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if !model.hits.isEmpty {
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.hits.enumerated()), id: \.element.id) { index, hit in
                            HStack(spacing: 12) {
                                Text(snippet(hit.text)).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(date(hit)).foregroundStyle(.secondary)
                            }
                            .font(.system(size: 14))
                            .padding(.horizontal, 10)
                            .frame(height: Self.rowHeight)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(index == selection ? Color.primary.opacity(0.08) : .clear)
                            )
                            .contentShape(Rectangle())
                            .onHover { if $0 { selection = index } }
                            .onTapGesture { open(index) }
                        }
                    }
                    .padding(6)
                    .background(NoBounce())
                }
                // As tall as the results, up to about a dozen rows.
                .frame(height: min(400, CGFloat(model.hits.count) * Self.rowHeight + 12))
            } else if !model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Divider()
                Text("Nothing found")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
        .frame(maxWidth: 600)
        .foregroundStyle(Color(nsColor: Style.text))
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: Style.panel))
                .shadow(color: .black.opacity(0.15), radius: 20, y: 8)
        )
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .onAppear { focused = true }
    }

    private func move(_ delta: Int, scroller: ScrollViewProxy) {
        guard !model.hits.isEmpty else { return }
        selection = min(model.hits.count - 1, max(0, selection + delta))
        scroller.scrollTo(model.hits[selection].id)
    }

    private func open(_ index: Int) {
        guard model.hits.indices.contains(index) else { return }
        model.open(model.hits[index])
    }

    /// The line with what matched highlighted. A long line starts near its
    /// first match, so the match is in view; only what fits in a row is kept.
    /// Matching runs on the plain string and the result is built in pieces:
    /// searching inside an AttributedString is far too slow for long lines.
    private func snippet(_ text: String) -> AttributedString {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let words = model.query.split(whereSeparator: \.isWhitespace).map(String.init)

        var start = text.startIndex
        var prefix = ""
        let first = words.compactMap { text.range(of: $0, options: options) }.min { $0.lowerBound < $1.lowerBound }
        if let first, text.distance(from: text.startIndex, to: first.lowerBound) > 24 {
            start = text.index(first.lowerBound, offsetBy: -12)
            if let space = text[start..<first.lowerBound].firstIndex(of: " ") {
                start = text.index(after: space)
            }
            prefix = "…"
        }
        let end = text.index(start, offsetBy: 160, limitedBy: text.endIndex) ?? text.endIndex
        let shown = text[start..<end]

        var matches: [Range<Substring.Index>] = []
        for word in words {
            var from = shown.startIndex
            while from < shown.endIndex, let match = shown.range(of: word, options: options, range: from..<shown.endIndex) {
                matches.append(match)
                from = match.upperBound
            }
        }

        var result = AttributedString(prefix)
        var cursor = shown.startIndex
        for match in matches.sorted(by: { $0.lowerBound < $1.lowerBound }) where match.lowerBound >= cursor {
            result += AttributedString(shown[cursor..<match.lowerBound])
            var marked = AttributedString(shown[match])
            marked.backgroundColor = Color.primary.opacity(0.16)
            result += marked
            cursor = match.upperBound
        }
        result += AttributedString(shown[cursor...])
        return result
    }

    /// "now" for lines in the note now; the day it was written otherwise.
    private func date(_ hit: History.Hit) -> String {
        if hit.isCurrent { return "now" }
        guard let first = hit.first else { return "" }
        return model.history.versions[first].date.dayLabel
    }
}
