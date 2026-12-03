import Foundation

/// Line edits made on two devices are both applied to their common base.
/// Where both changed the same part of the note, both readings are kept.
public enum LineMerge {
    public static func merge(base: String, ours: String, theirs: String) -> String {
        if ours == theirs || theirs == base { return ours }
        if ours == base { return theirs }

        let baseLines = base.components(separatedBy: "\n")
        var localEdits = edits(from: baseLines, to: ours.components(separatedBy: "\n"))[...]
        var remoteEdits = edits(from: baseLines, to: theirs.components(separatedBy: "\n"))[...]
        let editedRanges = overlappingRanges(localEdits.map(\.range) + remoteEdits.map(\.range))

        var mergedLines: [String] = []
        var unchangedStart = 0

        for range in editedRanges {
            let localLines = takeReplacement(from: &localEdits, in: range, base: baseLines)
            let remoteLines = takeReplacement(from: &remoteEdits, in: range, base: baseLines)

            mergedLines += baseLines[unchangedStart..<range.lowerBound]
            mergedLines += keepingBoth(localLines, remoteLines)
            unchangedStart = range.upperBound
        }

        mergedLines += baseLines[unchangedStart...]

        return mergedLines.joined(separator: "\n")
    }

    private struct Edit {
        let range: Range<Int>
        let replacement: ArraySlice<String>
    }

    /// The gaps between unchanged lines are the replacements. The end index
    /// is an anchor too, for edits after the last unchanged line.
    private static func edits(from baseLines: [String], to updatedLines: [String]) -> [Edit] {
        var removedOffsets = IndexSet()
        var insertedOffsets = IndexSet()

        for change in updatedLines.difference(from: baseLines) {
            switch change {
            case .remove(let offset, _, _): removedOffsets.insert(offset)
            case .insert(let offset, _, _): insertedOffsets.insert(offset)
            }
        }

        let keptInBase = baseLines.indices.filter { !removedOffsets.contains($0) } + [baseLines.endIndex]
        let keptInUpdate = updatedLines.indices.filter { !insertedOffsets.contains($0) } + [updatedLines.endIndex]

        var edits: [Edit] = []
        var baseStart = 0
        var updateStart = 0

        for (baseEnd, updateEnd) in zip(keptInBase, keptInUpdate) {
            let hasGap = baseStart < baseEnd || updateStart < updateEnd

            if hasGap {
                edits.append(Edit(range: baseStart..<baseEnd, replacement: updatedLines[updateStart..<updateEnd]))
            }

            baseStart = baseEnd + 1
            updateStart = updateEnd + 1
        }

        return edits
    }

    /// Insertions at the same offset share a range. Replacements of adjacent
    /// lines stay apart, even when both devices deleted their line.
    private static func overlappingRanges(_ ranges: [Range<Int>]) -> [Range<Int>] {
        let orderedRanges = ranges.sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }
        var groups: [Range<Int>] = []

        for range in orderedRanges {
            if let lastGroup = groups.last, range.lowerBound < lastGroup.upperBound || range == lastGroup {
                groups[groups.count - 1] = lastGroup.lowerBound..<max(lastGroup.upperBound, range.upperBound)
            } else {
                groups.append(range)
            }
        }

        return groups
    }

    /// Empty when this side left the range alone.
    private static func takeReplacement(
        from edits: inout ArraySlice<Edit>, in range: Range<Int>, base baseLines: [String]
    ) -> [String] {
        let editsInRange = edits.prefix { $0.range == range || $0.range.lowerBound < range.upperBound }

        guard !editsInRange.isEmpty else { return [] }

        edits = edits.dropFirst(editsInRange.count)

        var lines: [String] = []
        var unchangedStart = range.lowerBound

        for edit in editsInRange {
            lines += baseLines[unchangedStart..<edit.range.lowerBound]
            lines += edit.replacement
            unchangedStart = edit.range.upperBound
        }

        lines += baseLines[unchangedStart..<range.upperBound]

        return lines
    }

    private static func keepingBoth(_ localLines: [String], _ remoteLines: [String]) -> [String] {
        if localLines.isEmpty { return remoteLines }
        if remoteLines.isEmpty || localLines == remoteLines { return localLines }

        var lines: [String] = []
        var copiedUpTo = 0

        // The local reading, with what only the remote one has put in at each edit.
        for remoteAddition in edits(from: localLines, to: remoteLines) {
            lines += localLines[copiedUpTo..<remoteAddition.range.upperBound]
            lines += remoteAddition.replacement
            copiedUpTo = remoteAddition.range.upperBound
        }

        lines += localLines[copiedUpTo...]

        return lines
    }
}
