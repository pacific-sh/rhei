import SwiftUI
import TropeCore

/// ⌘F: one field that searches the note and everything it ever held.
struct SearchPanel: View {
    let model: AppModel
    @FocusState private var focused: Bool
    @State private var selection = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search everything you ever wrote", text: Binding(
                    get: { model.query },
                    set: { model.setQuery($0); selection = 0 }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .focused($focused)
                .onSubmit { open(selection) }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                if !model.query.isEmpty {
                    Text(model.hits.count == 1 ? "1 line" : "\(model.hits.count) lines")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            if !model.hits.isEmpty {
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(model.hits.enumerated()), id: \.element.id) { index, hit in
                                HitRow(hit: hit, query: model.query, when: when(hit), isSelected: index == selection)
                                    .id(index)
                                    .onTapGesture { open(index) }
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 340)
                    .onChange(of: selection) { proxy.scrollTo(selection) }
                }
            } else if !model.query.isEmpty {
                Divider()
                Text("Never written")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(12)
            }
        }
        .frame(width: 540)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
        )
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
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

    /// "now", "since 14 Nov", or "14 Nov – 25 Nov" for a line that is gone.
    private func when(_ hit: History.Hit) -> String {
        let history = model.history
        guard let first = hit.first, let last = hit.last else { return "now" }
        let from = short(history.versions[first].date)
        if hit.isCurrent { return "since \(from)" }
        let to = short(history.versions[last].date)
        return from == to ? from : "\(from) – \(to)"
    }

    private func short(_ date: Date) -> String {
        Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
            ? date.formatted(.dateTime.day().month(.abbreviated))
            : date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

private struct HitRow: View {
    let hit: History.Hit
    let query: String
    let when: String
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(Highlight.attributed(hit.text, query: query))
                .font(.system(size: 13))
                .foregroundStyle(hit.isCurrent ? .primary : .secondary)
                .strikethrough(!hit.isCurrent, color: .secondary.opacity(0.6))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            Text(when)
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(hit.isCurrent ? Color.accentColor : .secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : .clear)
        )
        .contentShape(Rectangle())
    }
}
