import Foundation

/// Apply independent line edits directly. If both sides changed the same
/// part of the note, keep both readings in their original order.
public enum LineMerge {
    public static func merge(base: String, ours: String, theirs: String) -> String {
        if ours == theirs || theirs == base { return ours }
        if ours == base { return theirs }

        let original = base.components(separatedBy: "\n")
        var local = edits(from: original, to: ours.components(separatedBy: "\n"))[...]
        var remote = edits(from: original, to: theirs.components(separatedBy: "\n"))[...]
        let ranges = overlappingRanges(local.map(\.range) + remote.map(\.range))

        var merged: [String] = []
        var unchangedStart = 0
        for range in ranges {
            merged += original[unchangedStart..<range.lowerBound]
            let localLines = takeReplacement(from: &local, in: range, base: original)
            let remoteLines = takeReplacement(from: &remote, in: range, base: original)
            merged += keepingBoth(localLines, remoteLines)
            unchangedStart = range.upperBound
        }
        merged += original[unchangedStart...]
        return merged.joined(separator: "\n")
    }

    private struct Edit {
        let range: Range<Int>
        let replacement: ArraySlice<String>
    }

    /// The gaps between unchanged lines are the replacements. The end index
    /// also acts as an anchor for edits after the last unchanged line.
    private static func edits(from base: [String], to updated: [String]) -> [Edit] {
        let difference = updated.difference(from: base)
        var removed = IndexSet()
        var inserted = IndexSet()
        for change in difference {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        let keptInBase = base.indices.filter { !removed.contains($0) } + [base.endIndex]
        let keptInUpdate = updated.indices.filter { !inserted.contains($0) } + [updated.endIndex]
        var edits: [Edit] = []
        var baseStart = 0
        var updateStart = 0
        for (baseEnd, updateEnd) in zip(keptInBase, keptInUpdate) {
            if baseStart < baseEnd || updateStart < updateEnd {
                edits.append(Edit(range: baseStart..<baseEnd, replacement: updated[updateStart..<updateEnd]))
            }
            baseStart = baseEnd + 1
            updateStart = updateEnd + 1
        }
        return edits
    }

    /// Insertions at the same offset share a range. Replacements on adjacent
    /// lines stay separate, even when both devices deleted their line.
    private static func overlappingRanges(_ ranges: [Range<Int>]) -> [Range<Int>] {
        let ordered = ranges.sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }
        var groups: [Range<Int>] = []
        for next in ordered {
            if let last = groups.last, next.lowerBound < last.upperBound || next == last {
                groups[groups.count - 1] = last.lowerBound..<max(last.upperBound, next.upperBound)
            } else {
                groups.append(next)
            }
        }
        return groups
    }

    /// One side's reading of `range`, taking that side's edits there off the
    /// front of `edits`. Empty when the side left the range alone.
    private static func takeReplacement(
        from edits: inout ArraySlice<Edit>, in range: Range<Int>, base: [String]
    ) -> [String] {
        let changes = edits.prefix { $0.range == range || $0.range.lowerBound < range.upperBound }
        guard !changes.isEmpty else { return [] }
        edits = edits.dropFirst(changes.count)

        var lines: [String] = []
        var unchangedStart = range.lowerBound
        for edit in changes {
            lines += base[unchangedStart..<edit.range.lowerBound]
            lines += edit.replacement
            unchangedStart = edit.range.upperBound
        }
        lines += base[unchangedStart..<range.upperBound]
        return lines
    }

    private static func keepingBoth(_ local: [String], _ remote: [String]) -> [String] {
        if local.isEmpty { return remote }
        if remote.isEmpty || local == remote { return local }

        // Copy the local reading, inserting the remote additions at each edit.
        // Lines shared by both readings are already present in the local copy.
        var lines: [String] = []
        var start = 0
        for edit in edits(from: local, to: remote) {
            lines += local[start..<edit.range.upperBound]
            lines += edit.replacement
            start = edit.range.upperBound
        }
        lines += local[start...]
        return lines
    }
}
