import RheiNote
import SwiftUI

struct SearchPanel: View {
    private static let tallestResultsList: CGFloat = 400
    private static let resultsListPadding: CGFloat = 6

    let model: AppModel

    @FocusState private var isQueryFocused: Bool
    @State private var selectedRow = 0

    var body: some View {
        let hasQuery = !model.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty

        ScrollViewReader { scroller in
            VStack(spacing: 0) {
                queryField(scroller)

                if !model.searchHits.isEmpty {
                    Divider()
                    results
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

    private func queryField(_ scroller: ScrollViewProxy) -> some View {
        TextField("Search history", text: query)
            .textFieldStyle(.plain)
            .font(.system(size: 16))
            .focused($isQueryFocused)
            .onSubmit { open(row: selectedRow) }
            .onKeyPress(.downArrow) {
                moveSelection(by: 1, scroller)

                return .handled
            }
            .onKeyPress(.upArrow) {
                moveSelection(by: -1, scroller)

                return .handled
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
    }

    private var query: Binding<String> {
        Binding {
            model.searchQuery
        } set: { newQuery in
            model.search(for: newQuery)
            selectedRow = 0
        }
    }

    private var results: some View {
        let heightOfAllRows = CGFloat(model.searchHits.count) * SearchResultRow.height + 2 * Self.resultsListPadding

        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(model.searchHits.enumerated()), id: \.element.id) { row, hit in
                    SearchResultRow(
                        line: Snippet(line: hit.text, query: model.searchQuery).highlighted,
                        day: dayWritten(hit),
                        isSelected: row == selectedRow
                    )
                    .onHover { isHovered in
                        if isHovered {
                            selectedRow = row
                        }
                    }
                    .onTapGesture { open(row: row) }
                }
            }
            .padding(Self.resultsListPadding)
            .background(NoBounce())
        }
        .frame(height: min(Self.tallestResultsList, heightOfAllRows))
    }

    private var nothingFound: some View {
        Text("Nothing found")
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
    }

    private func moveSelection(by step: Int, _ scroller: ScrollViewProxy) {
        guard !model.searchHits.isEmpty else { return }

        let lastRow = model.searchHits.count - 1

        selectedRow = min(lastRow, max(0, selectedRow + step))
        scroller.scrollTo(model.searchHits[selectedRow].id)
    }

    private func open(row: Int) {
        guard model.searchHits.indices.contains(row) else { return }

        model.open(model.searchHits[row])
    }

    private func dayWritten(_ hit: History.Hit) -> String {
        if hit.isInCurrentNote { return "now" }

        return hit.firstVersion?.date.dayLabel ?? ""
    }
}
