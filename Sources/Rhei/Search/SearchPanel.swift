import RheiNote
import SwiftUI

struct SearchPanel: View {
    private static let tallestResultsList: CGFloat = 400
    private static let resultsListPadding: CGFloat = 6

    let navigation: Navigation

    @FocusState private var isQueryFocused: Bool
    @State private var selectedRow = 0

    var body: some View {
        let hits = navigation.searchHits
        let hasQuery = !navigation.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty

        ScrollViewReader { scroller in
            VStack(spacing: 0) {
                queryField(searching: hits, scroller)

                if !hits.isEmpty {
                    Divider()
                    results(hits)
                } else if hasQuery {
                    Divider()
                    nothingFound
                }
            }
        }
        .frame(maxWidth: 600)
        .foregroundStyle(Color.ink)
        .floating(in: RoundedRectangle(cornerRadius: 10), hasShadow: true)
        .onAppear { isQueryFocused = true }
    }

    private var query: Binding<String> {
        Binding {
            navigation.searchQuery
        } set: { newQuery in
            navigation.search(for: newQuery)
            selectedRow = 0
        }
    }

    private var nothingFound: some View {
        Text("Nothing found")
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
    }

    private func queryField(searching hits: [History.Hit], _ scroller: ScrollViewProxy) -> some View {
        TextField("Search history", text: query)
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .focused($isQueryFocused)
            .onSubmit { open(row: selectedRow, of: hits) }
            .onKeyPress(.downArrow) {
                moveSelection(by: 1, in: hits, scroller)

                return .handled
            }
            .onKeyPress(.upArrow) {
                moveSelection(by: -1, in: hits, scroller)

                return .handled
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
    }

    private func results(_ hits: [History.Hit]) -> some View {
        let heightOfAllRows = CGFloat(hits.count) * SearchResultRow.height + 2 * Self.resultsListPadding

        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(hits.enumerated()), id: \.element.id) { row, hit in
                    SearchResultRow(
                        line: Snippet(line: hit.text, query: navigation.searchQuery).highlighted,
                        day: dayWritten(hit),
                        isSelected: row == selectedRow
                    )
                    .onHover { isHovered in
                        if isHovered {
                            selectedRow = row
                        }
                    }
                    .onTapGesture { navigation.open(hit) }
                }
            }
            .padding(Self.resultsListPadding)
            .background(NoBounce())
        }
        .frame(height: min(Self.tallestResultsList, heightOfAllRows))
    }

    private func moveSelection(by step: Int, in hits: [History.Hit], _ scroller: ScrollViewProxy) {
        guard !hits.isEmpty else { return }

        let lastRow = hits.count - 1

        selectedRow = min(lastRow, max(0, selectedRow + step))
        scroller.scrollTo(hits[selectedRow].id)
    }

    private func open(row: Int, of hits: [History.Hit]) {
        guard hits.indices.contains(row) else { return }

        navigation.open(hits[row])
    }

    private func dayWritten(_ hit: History.Hit) -> String {
        if hit.isInCurrentNote { return "now" }

        return hit.firstVersion?.date.dayLabel ?? ""
    }
}
