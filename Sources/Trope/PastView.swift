import SwiftUI
import TropeCore

/// The note as it stood at one version: read-only, with what was new that
/// day marked, and what is gone since struck through.
struct PastView: View {
    let model: AppModel
    let version: Int

    var body: some View {
        let lines = model.history.lines(atVersion: version, current: model.text)
        let match = firstMatch(in: lines)
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: lineGap) {
                ForEach(lines) { line in
                    LineRow(line: line, query: model.query) {
                        model.bringBack(line.text.trimmingCharacters(in: .whitespaces))
                    }
                    .id(line.id)
                }
            }
            .padding(.leading, Style.linePadding)
            .frame(maxWidth: Style.column, alignment: .leading)
            .padding(.horizontal, Style.minSideMargin)
            .padding(.top, Style.topMargin + 2)
            .padding(.bottom, Style.topMargin)
            .frame(maxWidth: .infinity)
        }
        // Opened from search: bring the line that matched into view.
        .onAppear { if let match { proxy.scrollTo(match, anchor: .center) } }
        .onChange(of: version) { if let match { proxy.scrollTo(match, anchor: .center) } }
        }
        .overlay(alignment: .top) {
            Header(date: model.history.versions[version].date, lines: lines)
                .frame(maxWidth: Style.column, alignment: .trailing)
                .padding(.horizontal, Style.minSideMargin)
                .padding(.top, 16)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        stops: [
                            .init(color: Color(nsColor: .textBackgroundColor), location: 0.6),
                            .init(color: Color(nsColor: .textBackgroundColor).opacity(0), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func firstMatch(in lines: [History.Line]) -> Int? {
        let words = model.query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }
        return lines.first { line in
            words.allSatisfy { line.text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }?.id
    }

    /// Matches the editor's line height: 15pt × 1.35 is about 24pt a line.
    private var lineGap: CGFloat { Style.fontSize * (Style.lineHeightMultiple - 1) + 1 }
}

private struct Header: View {
    let date: Date
    let lines: [History.Line]

    var body: some View {
        let new = lines.filter(\.isNew).count
        let gone = lines.filter(\.isGone).count
        HStack(spacing: 10) {
            Text(date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).year().hour().minute())
            if new > 0 {
                Label("\(new) new", systemImage: "circle.fill")
                    .labelStyle(DotLabelStyle())
            }
            if gone > 0 { Text("\(gone) done since").strikethrough() }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}

private struct DotLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            Circle().fill(Color.accentColor).frame(width: 5, height: 5)
            configuration.title
        }
    }
}

private struct LineRow: View {
    let line: History.Line
    let query: String
    let bringBack: () -> Void
    @State private var hovering = false

    var body: some View {
        if line.isBlank {
            Color.clear.frame(height: Style.fontSize * 1.2)
        } else {
            Text(Highlight.attributed(line.text, query: query))
                .font(.system(size: Style.fontSize))
                .foregroundStyle(line.isGone ? .secondary : .primary)
                .strikethrough(line.isGone, color: .secondary.opacity(0.6))
                .lineSpacing(Style.fontSize * (Style.lineHeightMultiple - 1))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topLeading) {
                    if line.isNew {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 5, height: 5)
                            .offset(x: -16, y: 7)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if hovering && line.isGone {
                        Button(action: bringBack) {
                            Label("Bring back", systemImage: "arrow.uturn.down")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color(nsColor: .controlBackgroundColor)))
                                .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor)))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                        .help("Put this line back at the end of the note")
                    }
                }
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }
    }
}

enum Highlight {
    /// The text with every word of the query marked.
    static func attributed(_ text: String, query: String) -> AttributedString {
        var result = AttributedString(text)
        for word in query.split(whereSeparator: \.isWhitespace) {
            var searchStart = result.startIndex
            while searchStart < result.endIndex,
                  let range = result[searchStart...].range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) {
                result[range].backgroundColor = Color.accentColor.opacity(0.22)
                searchStart = range.upperBound
            }
        }
        return result
    }
}
