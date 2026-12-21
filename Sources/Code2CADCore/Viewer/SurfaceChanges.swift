import Foundation

// What a size changes: the surfaces of one draft that are somewhere else in a draft with that size nudged.
// The viewers mark them in pink. A part that only moves along with a position (code2cad.json's anchors) hasn't changed.
public enum SurfaceChanges {
    public struct Part: Sendable {
        public let name: String
        public let before, after: [Float]  // triangles, nine numbers each
        public init(name: String, before: [Float], after: [Float]) { (self.name, self.before, self.after) = (name, before, after) }
    }

    public struct Change: Sendable {
        public let name: String
        public let moves: Bool  // nothing changed shape, so these are the surfaces that moved
        public let positions: [Float]
    }

    static let near = 0.07  // mm, above the meshing error of a draft
    static let cell = 3.0

    typealias P = SIMD3<Double>
    typealias Triangle = (P, P, P)

    // anchors: by axis, the positions that moved parts may follow, before and after
    public static func find(_ parts: [Part], anchorsBefore: [String: [Double]]?, anchorsAfter: [String: [Double]]?) -> [Change] {
        let moves = ["x", "y", "z"].map { k in
            [0.0] + (anchorsBefore?[k] ?? []).enumerated().compactMap { i, a in anchorsAfter?[k].flatMap { i < $0.count ? $0[i] - a : nil } }
        }
        struct Result { let name: String; let best, still: (shift: P, size: Double); let list: [Triangle]; let grid: Grid }
        let results = parts.map { part -> Result in
            let list = split(triangles(part.before), 2.5), next = triangles(part.after)
            let grid = Grid(next)
            // a part that only moves along has not changed, so line it up in the way that leaves the least
            var shifts = [P(0, 0, 0)]
            for z in moves[2] { for y in moves[1] { for x in moves[0] { shifts.append(P(x, y, z)) } } }
            if let m = middle(list), let n = middle(next) { shifts.append(n - m) }
            var keys: [String] = [], unique: [String: P] = [:]
            for s in shifts {
                let key = [s.x, s.y, s.z].map { fixed($0, 4) }.joined(separator: ",")
                if unique[key] == nil { keys.append(key) }
                unique[key] = s
            }
            var best: (shift: P, size: Double)?, still: (shift: P, size: Double)?
            for key in keys {
                let shift = unique[key]!
                let size = moved(list, grid, shift).reduce(0) { $0 + area($1) }
                if still == nil { still = (shift, size) }
                if best == nil || size < best!.size - 1 { best = (shift, size) }
            }
            return Result(name: part.name, best: best!, still: still!, list: list, grid: grid)
        }
        // when nothing changes shape, show what moves
        let useBest = results.contains { $0.best.size > 0.5 }
        return results.compactMap { r in
            let use = useBest ? r.best : r.still
            guard use.size > 0.5 else { return nil }
            let positions = refine(r.list, r.grid, use.shift).flatMap { t in [t.0, t.1, t.2].flatMap { [Float($0.x), Float($0.y), Float($0.z)] } }
            return Change(name: r.name, moves: !useBest, positions: positions)
        }
    }

    // MARK: -

    struct Cell: Hashable { let x, y, z: Int }

    final class Grid: @unchecked Sendable {
        var cells: [Cell: [Triangle]] = [:]
        init(_ list: [Triangle]) {
            for t in list {
                let lo = P(min(t.0.x, t.1.x, t.2.x), min(t.0.y, t.1.y, t.2.y), min(t.0.z, t.1.z, t.2.z)) - P(repeating: near)
                let hi = P(max(t.0.x, t.1.x, t.2.x), max(t.0.y, t.1.y, t.2.y), max(t.0.z, t.1.z, t.2.z)) + P(repeating: near)
                let (a, b) = (index(lo), index(hi))
                for x in a.x...b.x { for y in a.y...b.y { for z in a.z...b.z { cells[Cell(x: x, y: y, z: z), default: []].append(t) } } }
            }
        }
        func around(_ p: P) -> [Triangle] { cells[index(p)] ?? [] }
    }

    static func index(_ p: P) -> Cell { Cell(x: Int((p.x / cell).rounded(.down)), y: Int((p.y / cell).rounded(.down)), z: Int((p.z / cell).rounded(.down))) }

    static func triangles(_ positions: [Float]) -> [Triangle] {
        stride(from: 0, to: positions.count - 8, by: 9).map { i in
            let p = { (k: Int) in P(Double(positions[i + k]), Double(positions[i + k + 1]), Double(positions[i + k + 2])) }
            return (p(0), p(3), p(6))
        }
    }

    // cut in two until every side is short enough
    static func split(_ list: [Triangle], _ side: Double) -> [Triangle] {
        var done: [Triangle] = [], todo = list
        while let t = todo.popLast() {
            let corners = [t.0, t.1, t.2]
            let sides = (0..<3).map { length2(corners[$0] - corners[($0 + 1) % 3]) }
            let i = sides.firstIndex(of: sides.max()!)!
            if sides[i] < side * side { done.append(t); continue }
            let (a, b, c) = (corners[i], corners[(i + 1) % 3], corners[(i + 2) % 3])
            let m = (a + b) / 2
            todo.append((a, m, c))
            todo.append((m, b, c))
        }
        return done
    }

    // SIMD3 has no geometry outside Apple's simd module, and this builds on Linux too
    static func dot(_ a: P, _ b: P) -> Double { (a * b).sum() }
    static func length2(_ a: P) -> Double { dot(a, a) }
    static func length(_ a: P) -> Double { length2(a).squareRoot() }
    static func cross(_ a: P, _ b: P) -> P { P(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }

    static func area(_ t: Triangle) -> Double { length(cross(t.1 - t.0, t.2 - t.0)) / 2 }
    static func center(_ t: Triangle) -> P { (t.0 + t.1 + t.2) / 3 }

    static func moved(_ list: [Triangle], _ grid: Grid, _ shift: P) -> [Triangle] { list.filter { away(center($0), grid, shift) } }

    static func away(_ point: P, _ grid: Grid, _ shift: P) -> Bool {
        let p = point + shift
        return !grid.around(p).contains { distance2(p, $0) < near * near }
    }

    // smaller triangles where the change begins, for a clean border
    static func refine(_ list: [Triangle], _ grid: Grid, _ shift: P) -> [Triangle] {
        var whole: [Triangle] = [], border: [Triangle] = []
        for t in list {
            let c = center(t)
            let tests = ([c] + [t.0, t.1, t.2].map { $0 * 0.9 + c * 0.1 }).map { away($0, grid, shift) }
            if tests.allSatisfy({ $0 }) { whole.append(t) } else if tests.contains(true) { border.append(t) }
        }
        return whole + moved(split(border, 0.5), grid, shift)
    }

    static func middle(_ list: [Triangle]) -> P? {
        guard !list.isEmpty else { return nil }
        var lo = P(repeating: .infinity), hi = P(repeating: -.infinity)
        for t in list { for p in [t.0, t.1, t.2] { lo = pointwiseMin(lo, p); hi = pointwiseMax(hi, p) } }
        return (lo + hi) / 2
    }

    // squared distance from a point to a triangle, after Ericson, Real-Time Collision Detection
    static func distance2(_ p: P, _ t: Triangle) -> Double {
        let (a, b, c) = t
        let ab = b - a, ac = c - a, ap = p - a
        func to(_ o: P, _ d: P, _ s: Double) -> Double { length2(p - (o + d * s)) }
        let d1 = dot(ab, ap), d2 = dot(ac, ap)
        if d1 <= 0 && d2 <= 0 { return length2(ap) }
        let bp = p - b, d3 = dot(ab, bp), d4 = dot(ac, bp)
        if d3 >= 0 && d4 <= d3 { return length2(bp) }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { return to(a, ab, d1 / (d1 - d3)) }
        let cp = p - c, d5 = dot(ab, cp), d6 = dot(ac, cp)
        if d6 >= 0 && d5 <= d6 { return length2(cp) }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { return to(a, ac, d2 / (d2 - d6)) }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && d4 >= d3 && d5 >= d6 { return to(b, c - b, (d4 - d3) / (d4 - d3 + d5 - d6)) }
        let n = 1 / (va + vb + vc), v = vb * n, w = vc * n
        return to(a + ab * v, ac, w)
    }
}
