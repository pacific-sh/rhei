import SwiftUI
import TropeCore

/// ⌘F: searches the note and every earlier version of it. Type, then ↑↓ and
/// Return, or click; Esc or a click outside closes it.
struct SearchPanel: View {
    let model: AppModel
    @FocusState private var focused: Bool
    @State private var selection = 0

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search history", text: Binding(
                get: { model.query },
                set: { model.setQuery($0); selection = 0 }
            ))
            .textFieldStyle(.plain)
            .font(.system(size: 13, design: .monospaced))
            .focused($focused)
            .onSubmit { open(selection) }
            .onKeyPress(.downArrow) { move(1); return .handled }
            .onKeyPress(.upArrow) { move(-1); return .handled }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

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
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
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
                }
                .frame(maxHeight: 340)
            } else if !model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Divider()
                Text("Nothing found")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
        }
        .frame(width: 540)
        .foregroundStyle(Color(nsColor: Style.text))
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: Style.panel))
                .shadow(color: .black.opacity(0.15), radius: 20, y: 8)
        )
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
        .onAppear { focused = true }
    }

    private func move(_ delta: Int) {
        guard !model.hits.isEmpty else { return }
        selection = min(model.hits.count - 1, max(0, selection + delta))
    }

    private func open(_ index: Int) {
        guard model.hits.indices.contains(index) else { return }
        model.open(model.hits[index])
    }

    /// The line with what matched highlighted. A long line starts near its
    /// first match, so the match is in view.
    private func snippet(_ text: String) -> AttributedString {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let words = model.query.split(whereSeparator: \.isWhitespace).map(String.init)
        var line = text
        let first = words.compactMap { text.range(of: $0, options: options) }.min { $0.lowerBound < $1.lowerBound }
        if let first, text.distance(from: text.startIndex, to: first.lowerBound) > 24 {
            var start = text.index(first.lowerBound, offsetBy: -12)
            if let space = text[start..<first.lowerBound].firstIndex(of: " ") {
                start = text.index(after: space)
            }
            line = "…" + text[start...]
        }
        var result = AttributedString(line)
        for word in words {
            var from = result.startIndex
            while from < result.endIndex, let match = result[from...].range(of: word, options: options) {
                result[match].backgroundColor = Color.primary.opacity(0.16)
                from = match.upperBound
            }
        }
        return result
    }

    /// "now" for lines in the note now; the day it was written otherwise.
    private func date(_ hit: History.Hit) -> String {
        if hit.isCurrent { return "now" }
        guard let first = hit.first else { return "" }
        let date = model.history.versions[first].date
        return Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
            ? date.formatted(.dateTime.day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}
