import Foundation

/// Apply both devices' line edits to their common base. For overlapping edits,
/// keep both readings, ours first.
public enum LineMerge {
    public static func merge(base: String, ours: String, theirs: String) -> String {
        if ours == theirs || theirs == base { return ours }
        if ours == base { return theirs }

        let lines = base.components(separatedBy: "\n")
        let local = edits(from: lines, to: ours.components(separatedBy: "\n")).map { (edit: $0, local: true) }
        let remote = edits(from: lines, to: theirs.components(separatedBy: "\n")).map { (edit: $0, local: false) }
        let changes = (local + remote).sorted {
            let a = $0.edit.range, b = $1.edit.range
            return (a.lowerBound, a.upperBound) < (b.lowerBound, b.upperBound)
        }

        var result: [String] = []
        var cursor = 0
        var next = changes.startIndex
        while next < changes.endIndex {
            let first = next
            var range = changes[next].edit.range
            next += 1
            // Inserts at the same offset conflict. Adjacent replacements don't.
            while next < changes.endIndex {
                let other = changes[next].edit.range
                guard other.lowerBound < range.upperBound || other == range else { break }
                range = range.lowerBound..<max(range.upperBound, other.upperBound)
                next += 1
            }

            let group = changes[first..<next]
            let localLines = applying(group.filter(\.local).map(\.edit), to: lines, in: range)
            let remoteLines = applying(group.filter { !$0.local }.map(\.edit), to: lines, in: range)
            result += lines[cursor..<range.lowerBound]
            result += combine(localLines, remoteLines)
            cursor = range.upperBound
        }
        result += lines[cursor...]
        return result.joined(separator: "\n")
    }

    private struct Edit {
        let range: Range<Int>
        let replacement: ArraySlice<String>
    }

    private static func edits(from base: [String], to updated: [String]) -> [Edit] {
        let difference = updated.difference(from: base)
        var removed = IndexSet(), inserted = IndexSet()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        let keptBase = base.indices.filter { !removed.contains($0) } + [base.count]
        let keptNew = updated.indices.filter { !inserted.contains($0) } + [updated.count]
        var edits: [Edit] = []
        var oldStart = 0, newStart = 0
        for (oldEnd, newEnd) in zip(keptBase, keptNew) {
            if oldStart < oldEnd || newStart < newEnd {
                edits.append(Edit(range: oldStart..<oldEnd, replacement: updated[newStart..<newEnd]))
            }
            oldStart = oldEnd + 1
            newStart = newEnd + 1
        }
        return edits
    }

    private static func applying(_ edits: [Edit], to base: [String], in range: Range<Int>) -> [String] {
        guard !edits.isEmpty else { return [] }
        var result: [String] = []
        var cursor = range.lowerBound
        for edit in edits {
            result += base[cursor..<edit.range.lowerBound]
            result += edit.replacement
            cursor = edit.range.upperBound
        }
        result += base[cursor..<range.upperBound]
        return result
    }

    private static func combine(_ ours: [String], _ theirs: [String]) -> [String] {
        if ours.isEmpty { return theirs }
        if theirs.isEmpty || ours == theirs { return ours }
        // Keep both sequences in order. Shared lines and deliberate repetitions
        // survive exactly as often as needed to represent both edits.
        var result: [String] = []
        var cursor = 0
        for edit in edits(from: ours, to: theirs) {
            result += ours[cursor..<edit.range.upperBound]
            result += edit.replacement
            cursor = edit.range.upperBound
        }
        result += ours[cursor...]
        return result
    }
}
