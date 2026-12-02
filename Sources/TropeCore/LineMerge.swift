import Foundation

/// Three-way merge of two edits of the same note, line by line.
///
/// - A line added on either side is kept, where it was added.
/// - A line deleted on one side and untouched on the other is deleted, so
///   something done on one device stays done.
/// - Where both sides changed the same lines differently, both versions are
///   kept, ours first. Nothing is lost; the extra one is deleted by hand.
public enum LineMerge {
    public static func merge(base: String, ours: String, theirs: String) -> String {
        if ours == theirs { return ours }
        if ours == base { return theirs }
        if theirs == base { return ours }

        let b = base.components(separatedBy: "\n")
        let o = ours.components(separatedBy: "\n")
        let t = theirs.components(separatedBy: "\n")
        let inOurs = matches(b, o)
        let inTheirs = matches(b, t)

        var result: [String] = []
        var bi = 0, oi = 0, ti = 0
        // Base lines kept unchanged on both sides anchor the merge; what lies
        // between two anchors is resolved as one chunk.
        var anchors: [(Int, Int, Int)] = []
        for i in b.indices {
            if let j = inOurs[i], let k = inTheirs[i] { anchors.append((i, j, k)) }
        }
        anchors.append((b.count, o.count, t.count))

        for (i, j, k) in anchors {
            guard i >= bi, j >= oi, k >= ti else { continue }
            result += resolve(base: Array(b[bi..<i]), ours: Array(o[oi..<j]), theirs: Array(t[ti..<k]))
            if i < b.count { result.append(b[i]) }
            bi = i + 1
            oi = j + 1
            ti = k + 1
        }
        return result.joined(separator: "\n")
    }

    private static func resolve(base: [String], ours: [String], theirs: [String]) -> [String] {
        if ours == base { return theirs }
        if theirs == base || ours == theirs { return ours }
        // Both changed: keep ours, then whatever theirs has that ours doesn't.
        var seen = Set(ours)
        return ours + theirs.filter { seen.insert($0).inserted }
    }

    /// For each line of `a`, the line of `b` it stays as, along a longest
    /// common subsequence; nil where it was removed or changed.
    private static func matches(_ a: [String], _ b: [String]) -> [Int?] {
        let n = a.count, m = b.count
        var lengths = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lengths[i][j] = a[i] == b[j] ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }
        var result = [Int?](repeating: nil, count: n)
        var i = 0, j = 0
        while i < n, j < m {
            if a[i] == b[j] {
                result[i] = j
                i += 1
                j += 1
            } else if lengths[i + 1][j] >= lengths[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return result
    }
}
