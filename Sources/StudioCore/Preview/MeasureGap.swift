import Foundation

// How far two shapes of the measure tool are apart
extension MeasureShape {
    public struct Gap { public var far: Double, a, b: P, rough = false }
    public enum Says { case distance, centres, centre, nearest, angle, touching }
    public struct Between {
        public var says: Says, value: Double
        public var a, b: P  // the ends to draw
        public var rough = false
        public var near: Gap?  // how near they come, where that is another number
        public var angle: Double?
        public var same = false  // one centre
    }

    // boxes in boxes round points, straight pieces and triangles, so that only those near each other are compared
    final class Tree {
        let low, high: P
        let pieces: [[P]], halves: [Tree]

        init(_ all: [[P]]) {
            let first = all[0][0], low = all.reduce(first) { $1.reduce($0, pointwiseMin) }, high = all.reduce(first) { $1.reduce($0, pointwiseMax) }
            (self.low, self.high) = (low, high)
            guard all.count > 2 else { (pieces, halves) = (all, []); return }
            let size = high - low, axis = size.x >= size.y && size.x >= size.z ? 0 : size.y >= size.z ? 1 : 2
            let sorted = all.map { ($0.reduce(0) { $0 + $1[axis] } / Double($0.count), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
            (pieces, halves) = ([], [Tree(Array(sorted[..<(all.count / 2)])), Tree(Array(sorted[(all.count / 2)...]))])
        }

        func apart(_ other: Tree) -> Double { long(pointwiseMax(P(), pointwiseMax(low - other.high, other.low - high))) }

        func search(_ other: Tree, _ best: inout Gap) {
            if apart(other) >= best.far { return }
            if halves.isEmpty, other.halves.isEmpty {
                for s in pieces { for t in other.pieces { MeasureShape.compare(s, t, &best) } }
                return
            }
            let mine = !halves.isEmpty && (other.halves.isEmpty || distance(low, high) > distance(other.low, other.high))
            let pairs = mine ? halves.map { ($0, other) } : other.halves.map { (self, $0) }
            for (a, b) in pairs[1].0.apart(pairs[1].1) < pairs[0].0.apart(pairs[0].1) ? pairs.reversed() : pairs { a.search(b, &best) }
        }
    }

    // MARK: - points, straight pieces and triangles

    private static func onPiece(_ a: P, _ b: P, _ p: P) -> P {
        let d = b - a, l = dot(d, d)
        return l > 0 ? a + d * min(max(dot(p - a, d) / l, 0), 1) : a
    }

    private static func nearestOn(_ s: [P], _ p: P) -> P {
        if s.count == 1 { return s[0] }
        if s.count == 3 {
            let n = cross(s[1] - s[0], s[2] - s[0]), l = dot(n, n)
            if l > 0 {
                let at = p - n * (dot(p - s[0], n) / l)
                if contains(s, n, at) { return at }
            }
        }
        return sides(s).map { onPiece($0[0], $0[1], p) }.min { distance($0, p) < distance($1, p) }!
    }

    private static func contains(_ t: [P], _ n: P, _ p: P) -> Bool { (0..<3).allSatisfy { dot(cross(t[($0 + 1) % 3] - t[$0], p - t[$0]), n) >= 0 } }
    private static func sides(_ s: [P]) -> [[P]] { s.count == 1 ? [] : s.count == 2 ? [s] : [[s[0], s[1]], [s[1], s[2]], [s[2], s[0]]] }

    private static func betweenPieces(_ e: [P], _ f: [P]) -> (P, P) {
        let u = e[1] - e[0], v = f[1] - f[0], w = e[0] - f[0]
        let uu = dot(u, u), uv = dot(u, v), vv = dot(v, v), uw = dot(u, w), vw = dot(v, w), det = uu * vv - uv * uv
        let q = onPiece(f[0], f[1], e[0] + u * (det > 1e-12 * uu * vv ? min(max((uv * vw - vv * uw) / det, 0), 1) : 0))
        let p = onPiece(e[0], e[1], q)
        return (p, onPiece(f[0], f[1], p))
    }

    // where a straight piece goes through a triangle
    private static func through(_ e: [P], _ t: [P]) -> P? {
        let n = cross(t[1] - t[0], t[2] - t[0]), da = dot(e[0] - t[0], n), db = dot(e[1] - t[0], n)
        if da * db > 0 || da == db { return nil }
        let at = e[0] + (e[1] - e[0]) * (da / (da - db))
        return contains(t, n, at) ? at : nil
    }

    fileprivate static func compare(_ s: [P], _ t: [P], _ best: inout Gap) {
        func take(_ a: P, _ b: P) {
            let far = distance(a, b)
            if far < best.far { best = Gap(far: far, a: a, b: b) }
        }
        for p in s { take(p, nearestOn(t, p)) }
        for p in t { take(nearestOn(s, p), p) }
        for e in sides(s) {
            for f in sides(t) { let (a, b) = betweenPieces(e, f); take(a, b) }
            if t.count == 3, let at = through(e, t) { take(at, at) }
        }
        if s.count == 3 { for e in sides(t) { if let at = through(e, s) { take(at, at) } } }
    }

    // MARK: - the exact shapes

    private func onTriangles(_ p: P) -> Gap {
        var best = Gap(far: .infinity, a: p, b: p)
        tree.search(Tree([[p]]), &best)
        return best
    }

    // how far the triangles or straight pieces of something round can be from it
    private var sagging: Double { min(0.06, radius * 0.2) }

    // the place of the exact shape nearest to p
    func nearest(_ p: P) -> (at: P, rough: Bool) {
        switch kind {
        case .point: return (points[0], false)
        case .line: return (Self.onPiece(points[0], points[1], p), false)
        case .curve: return (onTriangles(p).a, true)
        case .face: return (onTriangles(p).a, true)
        case .circle:
            let out = Self.flat(p - center, way!)
            if Self.long(out) >= 1e-9 {
                let at = center + Self.unit(out) * radius
                if whole || onTriangles(at).far < sagging { return (at, false) }
            }
            // beside an arc that is one of its ends, and from its axis any place is as near
            return (center + Self.unit(Self.flat(onTriangles(p).a - center, way!)) * radius, false)
        case .flat:
            let at = p - normal! * Self.dot(p - triangles[0][0], normal!)
            if onTriangles(at).far < 1e-6 { return (at, false) }
        case .cylinder:
            let t = min(max(Self.dot(p - center, way!), -height / 2), height / 2)
            var out = Self.flat(p - center, way!)
            if Self.long(out) < 1e-6 { out = Self.flat(onTriangles(p).a - center, way!) }
            let at = center + way! * t + Self.unit(out) * radius
            if onTriangles(at).far < sagging { return (at, false) }
        case .sphere:
            let out = p - center, at = center + Self.unit(Self.long(out) < 1e-6 ? onTriangles(p).a - center : out) * radius
            if onTriangles(at).far < sagging { return (at, false) }
        }
        // past its rim, which is known exactly too
        let near = onTriangles(p), rim = edges.map { $0.nearest(p) }.min { Self.distance($0.at, p) < Self.distance($1.at, p) }
        return rim.flatMap { Self.distance($0.at, p) < near.far + 0.1 ? $0 : nil } ?? (near.a, true)
    }

    // how near two shapes come
    public func gap(_ other: MeasureShape) -> Gap {
        var start = Gap(far: .infinity, a: P(), b: P())
        tree.search(other.tree, &start)
        var a = (at: start.a, rough: false), b = (at: start.b, rough: false), far = Double.infinity
        // from the nearest places of the triangles to those of the exact shapes, each the nearest to the other
        for _ in 0..<200 {
            a = nearest(b.at)
            b = other.nearest(a.at)
            let now = Self.distance(a.at, b.at)
            if abs(far - now) < 1e-8 { break }
            far = now
        }
        return Gap(far: Self.distance(a.at, b.at), a: a.at, b: b.at, rough: a.rough || b.rough)
    }

    // MARK: - how two of them are measured

    // what it is when it goes on for ever: a point, a line or a plane
    private struct Carrier {
        let at: P
        var way: P?, normal: P?, round = false
        var fixed: Bool { way == nil && normal == nil }  // a point or a centre stays where it is

        func on(_ p: P) -> P { way.map { foot(p, at, $0) } ?? normal.map { p - $0 * dot(p - at, $0) } ?? at }
    }

    private var carrier: Carrier? {
        let half = sweep >= .pi - 0.01  // less of a circle isn't measured from its middle: a rounded corner
        switch kind {
        case .point: return Carrier(at: points[0])
        case .line: return Carrier(at: middle, way: way)
        case .flat: return Carrier(at: middle, normal: normal)
        case .circle, .sphere: return half ? Carrier(at: center, round: true) : nil
        case .cylinder: return half ? Carrier(at: center, way: way, round: true) : nil
        case .curve, .face: return nil
        }
    }

    public func between(_ other: MeasureShape) -> Between {
        let near = gap(other), c = carrier, d = other.carrier
        var angle: Double?, same = false
        if let c, let d, let u = c.way ?? c.normal, let v = d.way ?? d.normal {
            let turn = atan2(Self.long(Self.cross(u, v)), abs(Self.dot(u, v))) * 180 / .pi
            angle = (c.way == nil) == (d.way == nil) ? turn : 90 - turn
        }
        if angle ?? 0 < 0.05 { angle = nil }  // parallel
        if let c, let d, angle == nil {
            // from the middle of one straight across to the other, where that ends on it
            let forth = (c.at, d.on(c.at)), back = (c.on(d.at), d.at), ends = c.fixed ? [forth] : d.fixed ? [back] : [forth, back]
            let on = ends.first { a, b in (c.round || Self.distance(nearest(a).at, a) < 0.01) && (d.round || Self.distance(other.nearest(b).at, b) < 0.01) }
            var (a, b) = on ?? ends[0]
            let value = Self.distance(a, b)
            if on == nil, abs(value - near.far) < 1e-3 { (a, b) = (near.a, near.b) }
            let round = [c, d].filter(\.round).count
            if value > Self.fits { return Between(says: [.distance, .centre, .centres][round], value: value, a: a, b: b, near: abs(near.far - value) > Self.fits ? near : nil) }
            same = round == 2
        }
        let plain = [self, other].allSatisfy { $0.kind == .line || $0.kind == .flat }
        if let angle, plain, near.far <= Self.fits || kind == .flat && other.kind == .flat {
            return Between(says: .angle, value: angle, a: near.a, b: near.b, near: near.far > Self.fits ? near : nil)
        }
        return Between(says: near.far > Self.fits ? .nearest : .touching, value: near.far, a: near.a, b: near.b, rough: near.rough, angle: angle, same: same)
    }
}
