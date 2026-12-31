import Foundation

// What an edge or a face is, to measure on it: straight, round, flat… There are only its triangles and lines, but the corners of
// those lie on the exact shape. So a circle, a cylinder or a flat face is found again from them, and measured as such rather than as
// the triangles are. What is none of these is measured on its triangles, and is `rough`. In mm, where the parts are put together.
// The browser page has the same in distances.js
public final class MeasureShape {
    public typealias P = SIMD3<Double>
    public enum Kind { case point, line, circle, curve, flat, cylinder, sphere, face }

    public let kind: Kind
    public internal(set) var points: [P] = []  // along an edge, only the ends of a straight one
    public internal(set) var raw: [P] = []  // all of them
    public internal(set) var length = 0.0, radius = 0.0, sweep = 0.0, height = 0.0, area = 0.0
    public internal(set) var way: P?  // of a line, or the axis of something round
    public internal(set) var normal: P?
    public internal(set) var center = P(), middle = P()
    public internal(set) var whole = false, rough = false, roughArea = false
    public internal(set) var triangles: [[P]] = [], edges: [MeasureShape] = []
    public internal(set) var rim: [Int] = []  // which of the part's lines are round it
    lazy var tree = Tree(triangles.isEmpty ? points.count == 1 ? [points] : zip(points, points.dropFirst()).map { [$0, $1] } : triangles)

    static let fits = 1e-3  // how far a corner may be from the shape it is taken for: the files keep four decimals

    init(_ kind: Kind) { self.kind = kind }

    public static func point(_ at: P) -> MeasureShape {
        let shape = MeasureShape(.point)
        (shape.points, shape.middle) = ([at], at)
        return shape
    }

    // MARK: - an edge

    public static func edge(_ points: [P]) -> MeasureShape {
        let first = points[0], last = points[points.count - 1], chord = distance(first, last)
        if chord > 1e-6 {
            let way = (last - first) / chord
            if points.allSatisfy({ distance(foot($0, first, way), $0) < fits }) {
                let line = MeasureShape(.line)
                (line.points, line.raw, line.way, line.length, line.middle) = ([first, last], points, way, chord, (first + last) / 2)
                return line
            }
        }
        let steps = zip(points, points.dropFirst()).map(distance)
        let curve = MeasureShape(.curve)
        (curve.points, curve.raw, curve.length, curve.rough, curve.middle) = (points, points, steps.reduce(0, +), true, points[points.count / 2])
        // any curve that is the same from both ends has four points on a circle, so four count only when they are evenly spread
        if points.count < 4 || points.count == 4 && steps.max()! > steps.min()! * 1.01 { return curve }
        let b = points[Int((Double(points.count - 1) / 3).rounded())], c = points[Int((Double(2 * (points.count - 1)) / 3).rounded())]
        let way = unit(cross(b - first, c - first))
        guard way != P(), points.allSatisfy({ abs(dot($0 - first, way)) <= fits }), let round = circle(points, along: way) else { return curve }
        let sweep = steps.reduce(0) { $0 + 2 * asin(min(1, $1 / 2 / round.radius)) }
        if sweep > 2 * .pi + 0.01 { return curve }
        let circle = MeasureShape(.circle)
        (circle.points, circle.raw, circle.center, circle.radius, circle.way) = (points, points, round.center, round.radius, way)
        (circle.sweep, circle.whole, circle.length, circle.middle) = (sweep, chord < 1e-3, sweep * round.radius, points[points.count / 2])
        return circle
    }

    // MARK: - a face

    // corners: three for each of its triangles; lines: the edges of its part, from which its own are found
    public static func face(_ corners: [P], lines: [MeasureShape]) -> MeasureShape {
        // the lines are rounded and the triangles aren't, so a corner is known in each cell it is nearly in
        let cell = 0.01
        var ids: [SIMD3<Int>: [Int]] = [:], points: [P] = []
        func at(_ p: P) -> SIMD3<Int> { SIMD3<Int>(p / cell, rounding: .down) }
        func known(_ p: P) -> Int? { ids[at(p)]?.first { distance(points[$0], p) < 1e-3 } }
        func id(_ p: P) -> Int {
            if let n = known(p) { return n }
            points.append(p)
            let low = at(p - 1e-3), high = at(p + 1e-3)
            for x in low.x...high.x { for y in low.y...high.y { for z in low.z...high.z { ids[SIMD3(x, y, z), default: []].append(points.count - 1) } } }
            return points.count - 1
        }
        func between(_ a: Int, _ b: Int) -> SIMD2<Int> { SIMD2(min(a, b), max(a, b)) }
        var triangles: [[P]] = [], sides: [SIMD2<Int>: Int] = [:], area = 0.0, widest = 0.0, normal = P(), inside = P()
        for i in stride(from: 0, to: corners.count - 2, by: 3) {
            let n = (0..<3).map { id(corners[i + $0]) }, t = n.map { points[$0] }
            triangles.append(t)
            for k in 0..<3 { sides[between(n[k], n[(k + 1) % 3]), default: 0] += 1 }
            let facing = cross(t[1] - t[0], t[2] - t[0]), size = long(facing) / 2
            area += size
            if size > widest { (widest, normal, inside) = (size, unit(facing), (t[0] + t[1] + t[2]) / 3) }
        }
        let rim = lines.indices.filter { n in
            let on = lines[n].raw.map(known)
            return on.count > 1 && !on.contains(nil) && sides[between(on[0]!, on[1]!)] == 1
        }
        let edges = rim.map { lines[$0] }
        func made(_ kind: Kind) -> MeasureShape {
            let face = MeasureShape(kind)
            (face.triangles, face.rim, face.edges, face.area, face.middle, face.roughArea) = (triangles, rim, edges, area, inside, true)
            return face
        }
        if let first = points.first, points.allSatisfy({ abs(dot($0 - first, normal)) < 2 * fits }) {
            let face = made(.flat)
            (face.normal, face.roughArea) = (normal, edges.contains { $0.kind != .line })
            return face
        }
        // the way a cylinder goes is that of its straight edges and square to its round ones, or square to two of its triangles
        let ways = edges.compactMap(\.way) + triangles.prefix(40).compactMap { t in
            let way = cross(unit(cross(t[1] - t[0], t[2] - t[0])), normal)
            return long(way) > 0.1 ? unit(way) : nil
        }
        var tried: [P] = []
        for way in ways where !tried.contains(where: { abs(dot($0, way)) > 1 - 1e-9 }) {
            tried.append(way)
            guard let round = circle(points, along: way) else { continue }
            var columns: [P] = []
            for p in points where !columns.contains(where: { long(flat($0 - p, way)) < 2 * fits }) { columns.append(p) }
            if columns.count < 4 || columns.count < 5 && !edges.contains(where: { $0.kind == .circle && abs($0.radius - round.radius) < 2 * fits }) { continue }
            let far = points.map { dot($0 - round.center, way) }, low = far.min()!, high = far.max()!, (u, v) = across(way)
            let turns = columns.map { atan2(dot($0 - round.center, v), dot($0 - round.center, u)) }.sorted()
            let gap = max(turns[0] + 2 * .pi - turns[turns.count - 1], zip(turns, turns.dropFirst()).map { $1 - $0 }.max()!)
            let face = made(.cylinder)
            (face.way, face.radius, face.center, face.height, face.sweep) = (way, round.radius, round.center + way * (low + high) / 2, high - low, 2 * .pi - (gap > 1 ? gap : 0))
            return face
        }
        // a cone's two rims are on a sphere too, so it needs a corner away from them
        if points.count > Set(edges.flatMap(\.raw).compactMap(known)).count + 3, let ball = sphere(points) {
            let face = made(.sphere)
            (face.center, face.radius, face.sweep) = (ball.center, ball.radius, 2 * .pi)
            return face
        }
        let face = made(.face)
        face.rough = true
        return face
    }

    // MARK: - round shapes through points

    // the circle through points seen along `way`, nil when they aren't on one
    private static func circle(_ points: [P], along way: P) -> (center: P, radius: Double)? {
        let (u, v) = across(way), from = points.reduce(P(), +) / Double(points.count), flat = points.map { SIMD2(dot($0 - from, u), dot($0 - from, v)) }
        var uu = 0.0, uv = 0.0, vv = 0.0, ur = 0.0, vr = 0.0, rr = 0.0
        for p in flat {
            let r = p.x * p.x + p.y * p.y
            uu += p.x * p.x; uv += p.x * p.y; vv += p.y * p.y; ur += p.x * r; vr += p.y * r; rr += r
        }
        let det = uu * vv - uv * uv
        guard det >= 1e-12 * (uu + vv) * (uu + vv), det > 0 else { return nil }
        let x = (ur * vv - vr * uv) / det / 2, y = (vr * uu - ur * uv) / det / 2, radius = (x * x + y * y + rr / Double(flat.count)).squareRoot()
        guard flat.allSatisfy({ abs(hypot($0.x - x, $0.y - y) - radius) <= fits }) else { return nil }
        return (from + u * x + v * y, radius)
    }

    private static func sphere(_ points: [P]) -> (center: P, radius: Double)? {
        let from = points.reduce(P(), +) / Double(points.count)
        var a = P(), b = P(), c = P(), right = P(), all = 0.0
        for p in points {
            let d = p - from, r = dot(d, d)
            a += d * d.x; b += d * d.y; c += d * d.z
            right += d * (r / 2)
            all += r
        }
        let det = dot(a, cross(b, c))
        guard abs(det) >= 1e-9 * all * all * all, det != 0 else { return nil }
        let by = P(dot(right, cross(b, c)), dot(right, cross(c, a)), dot(right, cross(a, b))) / det
        let center = from + by, radius = (dot(by, by) + all / Double(points.count)).squareRoot()
        return points.allSatisfy { abs(distance($0, center) - radius) < fits } ? (center, radius) : nil
    }

    // MARK: - vectors

    static func dot(_ a: P, _ b: P) -> Double { SurfaceChanges.dot(a, b) }
    static func cross(_ a: P, _ b: P) -> P { SurfaceChanges.cross(a, b) }
    static func long(_ a: P) -> Double { SurfaceChanges.length(a) }
    static func distance(_ a: P, _ b: P) -> Double { long(a - b) }
    static func unit(_ a: P) -> P { long(a) > 0 ? a / long(a) : P() }
    static func flat(_ a: P, _ way: P) -> P { a - way * dot(a, way) }  // without what goes that way
    static func foot(_ p: P, _ at: P, _ way: P) -> P { at + way * dot(p - at, way) }
    static func across(_ way: P) -> (P, P) {
        let u = unit(cross(abs(way.x) < 0.7 ? P(1, 0, 0) : P(0, 1, 0), way))
        return (u, cross(way, u))
    }
}
