// Neighbouring changed lines are one change to git. Here each line gets its own, so that one can go back without the others
extension GitHunk {
    // One hunk per line there is now, with the committed lines it takes the place of: none when it is new, more than one
    // when the lines beside it were deleted. All of them together are this hunk. new: the lines as they are now
    public func byLine(_ new: [String]) -> [GitHunk] {
        guard count > 1, new.count == count else { return [self] }
        var before = [[String]](repeating: [], count: count)
        var from = (old: 0, new: 0)
        // lines that aren't like any other go together in their order, and what is left over goes with the line above
        func fill(to: (old: Int, new: Int)) {
            for (i, line) in old[from.old..<to.old].enumerated() {
                before[max(min(from.new + i, to.new - 1), 0)].append(line)
            }
        }
        for pair in Self.alike(old, new) {
            fill(to: pair)
            before[pair.new].append(old[pair.old])
            from = (pair.old + 1, pair.new + 1)
        }
        fill(to: (old.count, count))
        return before.enumerated().map { GitHunk(at: at + $0.offset, count: 1, old: $0.element) }
    }

    // the pairs of lines that are mostly the same, in order, which keep the most text
    private static func alike(_ old: [String], _ new: [String]) -> [(old: Int, new: Int)] {
        guard !old.isEmpty, old.count * new.count <= 40_000 else { return [] }  // a file written anew has no lines to follow
        let a = old.map(letters), b = new.map(letters)
        let shared = a.map { x in b.map { Self.shared(x, $0) } }
        var best = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in a.indices.reversed() {
            for j in b.indices.reversed() {
                best[i][j] = max(best[i + 1][j], best[i][j + 1], shared[i][j] > 0 ? shared[i][j] + best[i + 1][j + 1] : 0)
            }
        }
        var pairs: [(old: Int, new: Int)] = [], i = 0, j = 0
        while i < a.count, j < b.count {
            if shared[i][j] > 0, best[i][j] == shared[i][j] + best[i + 1][j + 1] {
                pairs.append((i, j))
                (i, j) = (i + 1, j + 1)
            } else if best[i][j] == best[i + 1][j] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }

    private static func letters(_ line: String) -> [UInt8] { line.utf8.filter { $0 != 32 && $0 != 9 } }

    // how much two lines start and end the same, 0 when that is less than half of the longer one
    private static func shared(_ a: [UInt8], _ b: [UInt8]) -> Int {
        let start = zip(a, b).prefix { $0 == $1 }.count
        let end = zip(a.dropFirst(start).reversed(), b.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        return (start + end) * 2 >= max(a.count, b.count) ? start + end : 0
    }
}
