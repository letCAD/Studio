import Foundation

// Where each part goes when a model is shown apart and code2cad.json doesn't say: up, in the order they lift off each other, as far
// as it takes to clear the ones below. A cube comes out of its box, a lid off it, and the screws out of the lid. Parts that are only
// beside each other move away from the middle instead. The browser page has the same in explode-order.js
public enum LiftOrder {
    public typealias P = SIMD3<Double>
    private typealias Box = PartStops.Box

    private static let cells = 96.0  // along the longer side of where two parts are over each other: of the whole model, a standoff would get only a few

    // parts: three corners for each triangle. Gives how far each goes, in mm
    public static func apart(_ parts: [[SIMD3<Float>]]) -> [P] {
        let boxes = parts.map { corners -> Box in
            let first = corners.first ?? .zero
            return Box(low: P(corners.reduce(first) { pointwiseMin($0, $1) }), high: P(corners.reduce(first) { pointwiseMax($0, $1) }))
        }
        guard let all = Box.all(boxes) else { return [] }
        let gap = SurfaceChanges.length(all.size) * 0.08

        // on[a]: the parts that a lifts off, before which they can't go up themselves
        var on = parts.map { _ in [Int]() }
        for a in parts.indices {
            for b in parts.indices where b > a {
                let from = pointwiseMax(boxes[a].low, boxes[b].low), size = pointwiseMin(boxes[a].high, boxes[b].high) - from
                guard min(size.x, size.y) > 0 else { continue }
                let cell = max(size.x, size.y) / cells, wide = Int((size.x / cell).rounded(.up)), deep = Int((size.y / cell).rounded(.up))
                let p = heights(parts[a], from, cell, wide, deep), q = heights(parts[b], from, cell, wide, deep)
                let both = p.indices.filter { p[$0].low <= p[$0].high && q[$0].low <= q[$0].high }
                guard !both.isEmpty else { continue }
                // over how many cells each would hit the other on its way up. One inside a closed other is held both ways, and pressed or
                // screwed ones overlap a little: the one held less goes
                let aHeld = both.filter { q[$0].high > p[$0].low + 0.01 }.count, bHeld = both.filter { p[$0].high > q[$0].low + 0.01 }.count
                let aUp = aHeld != bHeld ? aHeld < bHeld : boxes[a].middle.z >= boxes[b].middle.z
                on[aUp ? a : b].append(aUp ? b : a)
            }
        }

        var up = [Int: Double](), left = Array(parts.indices)
        while !left.isEmpty {
            // parts that hold each other in a circle have no first one: then it's the one with the fewest under it, and the lowest of those
            let next = left.min { a, b in
                let (n, m) = (on[a].filter(left.contains).count, on[b].filter(left.contains).count)
                return n == m ? boxes[a].low.z < boxes[b].low.z : n < m
            }!
            left.removeAll { $0 == next }
            up[next] = on[next].compactMap { b in up[b].map { $0 + boxes[b].high.z - boxes[next].low.z + gap } }.reduce(0, max)
        }
        if up.values.contains(where: { $0 > 0 }) { return parts.indices.map { P(0, 0, up[$0]!) } }
        return boxes.map { let way = $0.middle - all.middle; return P(way.x, way.y, 0) * 0.6 }
    }

    // the lowest and highest place of the part over each cell's middle, low above high beside it
    private static func heights(_ corners: [SIMD3<Float>], _ from: P, _ cell: Double, _ wide: Int, _ deep: Int) -> [(low: Double, high: Double)] {
        var out = [(low: Double, high: Double)](repeating: (.infinity, -.infinity), count: wide * deep)
        for i in stride(from: 0, to: corners.count - 2, by: 3) {
            let a = P(corners[i]), b = P(corners[i + 1]) - a, c = P(corners[i + 2]) - a, area = b.x * c.y - c.x * b.y
            if area == 0 { continue }
            let low = (a + pointwiseMin(P(), pointwiseMin(b, c)) - from) / cell - 0.5, high = (a + pointwiseMax(P(), pointwiseMax(b, c)) - from) / cell - 0.5
            let x0 = max(low.x.rounded(.up), 0), x1 = min(high.x.rounded(.down), Double(wide - 1)), y0 = max(low.y.rounded(.up), 0), y1 = min(high.y.rounded(.down), Double(deep - 1))
            guard x0 <= x1, y0 <= y1 else { continue }
            for y in Int(y0)...Int(y1) {
                for x in Int(x0)...Int(x1) {
                    let px = from.x + (Double(x) + 0.5) * cell - a.x, py = from.y + (Double(y) + 0.5) * cell - a.y
                    let v = (px * c.y - c.x * py) / area, w = (b.x * py - px * b.y) / area
                    if v < 0 || w < 0 || v + w > 1 { continue }
                    let z = a.z + v * b.z + w * c.z, n = y * wide + x
                    out[n] = (min(out[n].low, z), max(out[n].high, z))
                }
            }
        }
        return out
    }
}
