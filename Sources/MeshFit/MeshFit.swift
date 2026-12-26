// How near two parts come, measured on their meshes instead of their exact shapes: a whole model in a fraction of a second,
// where OpenCascade can take minutes on a thread or a spring. As exact as the meshes, a few hundredths of a millimetre.
// Its own target, as projects build Studio without optimizing and this is some thirty times slower without.

import Foundation

public typealias Point = SIMD3<Double>

public struct MeshFit {
    public enum Kind: String, Sendable { case overlap, touch, gap }
    public let kind: Kind
    public let distance: Double  // 0 when they touch or overlap
    public let depth: Double  // how far one goes into the other, 0 unless they overlap
    public let points: (Point, Point)  // the nearest of each, or the deepest one and the surface it went through

    // nil when they are `reach` apart or more. Meshes of parts that only touch cross a little where they are round: what goes in
    // no more than `tolerance`, the error of both meshes, is touching, and so is a speck of less than 0.01 mm³
    public init?(_ a: PartMesh, _ b: PartMesh, within reach: Double, tolerance: Double) {
        guard !a.isEmpty, !b.isEmpty, a.box.squaredDistance(to: b.box) < reach * reach else { return nil }
        let near = a.nearest(b, within: reach)
        // the surfaces of a part wholly inside another can be far apart
        let deepest = [a.deepest(in: b, crossing: near?.squared == 0, tolerance: tolerance), b.deepest(in: a, crossing: near?.squared == 0, tolerance: tolerance)].compactMap { $0 }.max { $0.depth < $1.depth }
        if let deepest {
            (kind, distance, depth, points) = (.overlap, 0, deepest.depth, (deepest.point, deepest.surface))
        } else if let near {
            let apart = near.squared.squareRoot()
            (kind, distance, depth, points) = (apart < 1e-3 ? .touch : .gap, apart < 1e-3 ? 0 : apart, 0, (near.p, near.q))
        } else {
            return nil
        }
    }
}

struct Box {
    var low = Point(repeating: .infinity), high = Point(repeating: -.infinity)

    mutating func add(_ p: Point) { low = pointwiseMin(low, p); high = pointwiseMax(high, p) }

    func squaredDistance(to other: Box) -> Double {
        let apart = pointwiseMax(pointwiseMax(low - other.high, other.low - high), .zero)
        return dot(apart, apart)
    }

    func squaredDistance(to p: Point) -> Double {
        let apart = pointwiseMax(pointwiseMax(low - p, p - high), .zero)
        return dot(apart, apart)
    }

    // whether a line from p goes through, inverse: one over its direction
    func isHit(from p: Point, inverse: Point) -> Bool { enters(from: p, inverse: inverse) != nil }

    // how far along it goes in, 0 when p is inside
    func enters(from p: Point, inverse: Point) -> Double? {
        let one = (low - p) * inverse, other = (high - p) * inverse, enter = max(pointwiseMin(one, other).max(), 0)
        return enter <= pointwiseMax(one, other).min() ? enter : nil
    }

    var size: Double { dot(high - low, high - low) }
}

// two points, one on each surface, and how far apart they are
struct Pair { var squared: Double; var p, q: Point }

struct Triangle {
    var a, b, c: Point
    var corners: (Int, Int, Int)  // in the mesh's points, the same one for the triangles around it

    // the sides, each with the points it goes between
    var sides: [(Point, Point)] { [(a, b), (b, c), (c, a)] }

    func nearest(_ other: Triangle) -> Pair {
        for (p, q) in sides { if let t = other.crossing(p, q) { let at = p + t * (q - p); return Pair(squared: 0, p: at, q: at) } }
        for (p, q) in other.sides { if let t = crossing(p, q) { let at = p + t * (q - p); return Pair(squared: 0, p: at, q: at) } }
        var best = Pair(squared: .infinity, p: a, q: other.a)
        func take(_ p: Point, _ q: Point) {
            let squared = dot(p - q, p - q)
            if squared < best.squared { best = Pair(squared: squared, p: p, q: q) }
        }
        for p in [a, b, c] { if let q = other.below(p) { take(p, q) } }
        for q in [other.a, other.b, other.c] { if let p = below(q) { take(p, q) } }
        for (p, q) in sides { for (r, s) in other.sides { let (x, y) = nearestPoints(p, q, r, s); take(x, y) } }
        return best
    }

    func nearest(to p: Point) -> Point {
        if let q = below(p) { return q }
        var best = a, squared = Double.infinity
        for (from, to) in sides {
            let along = to - from, length = dot(along, along)
            let q = length < 1e-18 ? from : from + min(max(dot(p - from, along) / length, 0), 1) * along
            if dot(p - q, p - q) < squared { (best, squared) = (q, dot(p - q, p - q)) }
        }
        return best
    }

    // the point straight under p, nil when that's outside the triangle
    func below(_ p: Point) -> Point? {
        let u = b - a, v = c - a, n = cross(u, v), nn = dot(n, n)
        guard nn > 1e-24 else { return nil }
        let w = p - a, g = dot(cross(u, w), n) / nn, h = dot(cross(w, v), n) / nn
        guard g >= 0, h >= 0, g + h <= 1 else { return nil }
        return p - dot(w, n) / nn * n
    }

    // how far along p to q the triangle is crossed, from 0 to 1, or beyond q on a line without an end
    func crossing(_ p: Point, _ q: Point, endless: Bool = false) -> Double? {
        let u = b - a, v = c - a, along = q - p, h = cross(along, v), det = dot(u, h)
        guard abs(det) > 1e-15 else { return nil }  // in its plane
        let s = p - a, x = dot(s, h) / det
        guard x >= 0, x <= 1 else { return nil }
        let k = cross(s, u), y = dot(along, k) / det
        guard y >= 0, x + y <= 1 else { return nil }
        let t = dot(v, k) / det
        return t >= 0 && (endless || t <= 1) ? t : nil
    }
}

// the triangles of a part, in a tree of boxes
public final class PartMesh {
    struct Node { var box: Box; var left = -1, right = -1, from, to: Int }
    private(set) var triangles: [Triangle] = []
    private(set) var nodes: [Node] = []
    private var points: [Point] = []
    private lazy var neighbours = links()

    // a binary STL file, as the builds write them. Read here and not by Code2CADCore's STL, which isn't optimized
    public convenience init?(stl: Data) {
        guard stl.count >= 84 else { return nil }
        let count = stl.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 80, as: UInt32.self).littleEndian) }
        guard stl.count == 84 + count * 50 else { return nil }
        self.init(stl.withUnsafeBytes { bytes in
            (0..<count * 9).map { Float(bitPattern: bytes.loadUnaligned(fromByteOffset: 96 + $0 / 9 * 50 + $0 % 9 * 4, as: UInt32.self).littleEndian) }
        })
    }

    // nine numbers a triangle
    public init(_ positions: [Float]) {
        var known: [SIMD3<Float>: Int] = [:]
        known.reserveCapacity(positions.count / 18)
        func point(_ at: Int) -> Int {
            let key = SIMD3(positions[at], positions[at + 1], positions[at + 2])
            if let id = known[key] { return id }
            known[key] = points.count
            points.append(Point(key))
            return points.count - 1
        }
        triangles.reserveCapacity(positions.count / 9)
        for at in stride(from: 0, to: positions.count - 8, by: 9) {
            let corners = (point(at), point(at + 3), point(at + 6))
            triangles.append(Triangle(a: points[corners.0], b: points[corners.1], c: points[corners.2], corners: corners))
        }
        if !triangles.isEmpty { _ = divide(0, triangles.count) }
    }

    public var isEmpty: Bool { triangles.isEmpty }
    var box: Box { nodes[0].box }

    private func divide(_ from: Int, _ to: Int) -> Int {
        var box = Box(), middles = Box()
        for t in triangles[from..<to] { box.add(t.a); box.add(t.b); box.add(t.c); middles.add(t.a + t.b + t.c) }
        let me = nodes.count
        nodes.append(Node(box: box, from: from, to: to))
        if to - from <= 4 { return me }
        let size = middles.high - middles.low, axis = size.x > size.y ? (size.x > size.z ? 0 : 2) : (size.y > size.z ? 1 : 2)
        triangles[from..<to].sort { $0.a[axis] + $0.b[axis] + $0.c[axis] < $1.a[axis] + $1.b[axis] + $1.c[axis] }
        let half = (from + to) / 2
        let left = divide(from, half), right = divide(half, to)
        (nodes[me].left, nodes[me].right) = (left, right)
        return me
    }

    // the points a side goes to from each point
    private func links() -> [[Int]] {
        var out = [[Int]](repeating: [], count: points.count)
        for t in triangles {  // each side is in two triangles, once each way
            out[t.corners.0].append(t.corners.1); out[t.corners.1].append(t.corners.2); out[t.corners.2].append(t.corners.0)
        }
        return out
    }

    // whether a box around something comes that near to the boxes around a few triangles each, so it can be nearer than they are
    public func isNear(_ low: Point, _ high: Point, within reach: Double) -> Bool {
        let around = Box(low: low, high: high)
        func search(_ i: Int) -> Bool {
            guard nodes[i].box.squaredDistance(to: around) < reach * reach else { return false }
            return nodes[i].left < 0 || search(nodes[i].left) || search(nodes[i].right)
        }
        return !isEmpty && search(0)
    }

    // between the surfaces, nil when they are `reach` apart or more
    public func distance(to other: PartMesh, within reach: Double) -> Double? {
        guard !isEmpty, !other.isEmpty else { return nil }
        return nearest(other, within: reach).map { $0.squared.squareRoot() }
    }

    // the nearest points of both surfaces, nil when they are `reach` apart or more
    func nearest(_ other: PartMesh, within reach: Double) -> Pair? {
        var best = Pair(squared: reach * reach, p: .zero, q: .zero), found = false
        func search(_ i: Int, _ j: Int) {
            let a = nodes[i], b = other.nodes[j]
            guard best.squared > 0, a.box.squaredDistance(to: b.box) < best.squared else { return }
            if a.left < 0, b.left < 0 {
                for s in a.from..<a.to {
                    for t in b.from..<b.to {
                        let pair = triangles[s].nearest(other.triangles[t])
                        if pair.squared < best.squared { (best, found) = (pair, true) }
                    }
                }
            } else if b.left < 0 || a.left >= 0 && a.box.size > b.box.size {
                let leftFirst = nodes[a.left].box.squaredDistance(to: b.box) < nodes[a.right].box.squaredDistance(to: b.box)
                search(leftFirst ? a.left : a.right, j)
                search(leftFirst ? a.right : a.left, j)
            } else {
                let leftFirst = other.nodes[b.left].box.squaredDistance(to: a.box) < other.nodes[b.right].box.squaredDistance(to: a.box)
                search(i, leftFirst ? b.left : b.right)
                search(i, leftFirst ? b.right : b.left)
            }
        }
        search(0, 0)
        return found ? best : nil
    }

    // the point of this mesh that is furthest inside the other, nil when none is more than `tolerance`, or only a speck is
    func deepest(in other: PartMesh, crossing: Bool, tolerance: Double) -> (depth: Double, point: Point, surface: Point)? {
        var inside: [Int: (depth: Double, surface: Point)] = [:]
        func depth(_ p: Point) -> (depth: Double, surface: Point)? {
            guard other.contains(p) else { return nil }
            let surface = other.nearest(to: p)
            return (dot(p - surface, p - surface).squareRoot(), surface)
        }
        var start: [Int] = [], bodies: [Body] = [], cuts: [(from: Int, to: Int, at: [Double])] = []
        if crossing {
            cuts = crossings(other)
            start = Array(Set(cuts.flatMap { [$0.from, $0.to] }))
        } else {
            // no side goes through, so each body is wholly inside or outside: one point of it tells
            guard box.squaredDistance(to: other.box) == 0 else { return nil }
            var seen = [Bool](repeating: false, count: points.count)
            for first in points.indices where !seen[first] {
                start.append(first)
                seen[first] = true
                var next = [first]
                while let i = next.popLast() { for j in neighbours[i] where !seen[j] { seen[j] = true; next.append(j) } }
            }
        }
        // from there on to every point inside
        var seen = Set(start)
        while let i = start.popLast() {
            guard let found = depth(points[i]) else { continue }
            inside[i] = found
            for j in neighbours[i] where seen.insert(j).inserted { start.append(j) }
        }

        // the deep ones that sides join are one overlap
        var body: [Int: Int] = [:]
        for (first, found) in inside where found.depth > tolerance && body[first] == nil {
            var now = Body(depth: found.depth, point: points[first], surface: found.surface), next = [first]
            body[first] = bodies.count
            while let i = next.popLast() {
                now.add(points[i], inside[i]!)
                for j in neighbours[i] where body[j] == nil && inside[j]?.depth ?? 0 > tolerance { body[j] = bodies.count; next.append(j) }
            }
            bodies.append(now)
        }
        // how far along their sides they go, and the sides that go in and out again, as of two bars that cross
        for (from, to, at) in cuts {
            let (p, along) = (points[from], points[to] - points[from]), stops = [0] + at.sorted() + [1]
            for (s, t) in zip(stops, stops.dropFirst()) where t - s > 1e-6 {
                if let n = s == 0 ? body[from] : t == 1 ? body[to] : nil {
                    bodies[n].box.add(p + s * along)
                    bodies[n].box.add(p + t * along)
                } else if case let middle = p + (s + t) / 2 * along, let found = depth(middle), found.depth > tolerance {
                    var one = Body(depth: found.depth, point: middle, surface: found.surface)
                    // as wide as it's deep: nothing else says how wide
                    for end in [s, t] { one.box.add(p + end * along - found.depth); one.box.add(p + end * along + found.depth) }
                    bodies.append(one)
                }
            }
        }
        // a point that sticks out of a mesh by a tenth where a thread ends, say, is no overlap
        return bodies.sorted { $0.depth > $1.depth }.first { shares($0.box, with: other, more: 0.01) }.map { ($0.depth, $0.point, $0.surface) }
    }

    // points inside the other mesh next to each other, and the box around them
    private struct Body {
        var depth: Double, point, surface: Point
        var box = Box()

        mutating func add(_ p: Point, _ found: (depth: Double, surface: Point)) {
            box.add(p)
            box.add(found.surface)
            if found.depth > depth { (depth, point, surface) = (found.depth, p, found.surface) }
        }
    }

    // whether both meshes are solid in more than `volume` mm³ of the box, from a thousand points in it
    private func shares(_ box: Box, with other: PartMesh, more volume: Double) -> Bool {
        let size = box.high - box.low, each = size.x * size.y * size.z / 1000
        var found = 0.0
        for n in 0..<1000 where found <= volume {
            let at = box.low + size * (Point(Double(n % 10), Double(n / 10 % 10), Double(n / 100)) + 0.5) / 10
            if contains(at), other.contains(at) { found += each }
        }
        return found > volume
    }

    // the sides that go through the other's surface, and how far along
    private func crossings(_ other: PartMesh) -> [(from: Int, to: Int, at: [Double])] {
        var found: [SIMD2<Int>: [Double]] = [:]
        func search(_ i: Int, _ j: Int) {
            let a = nodes[i], b = other.nodes[j]
            guard a.box.squaredDistance(to: b.box) == 0 else { return }
            if a.left < 0, b.left < 0 {
                for t in triangles[a.from..<a.to] {
                    let (x, y, z) = t.corners
                    for (from, to) in [(x, y), (y, z), (z, x)] where from < to {  // once, not from both triangles
                        for o in other.triangles[b.from..<b.to] {
                            if let at = o.crossing(points[from], points[to]) { found[SIMD2(from, to), default: []].append(at) }
                        }
                    }
                }
            } else if b.left < 0 || a.left >= 0 && a.box.size > b.box.size {
                search(a.left, j)
                search(a.right, j)
            } else {
                search(i, b.left)
                search(i, b.right)
            }
        }
        search(0, 0)
        return found.map { ($0.key.x, $0.key.y, $0.value) }
    }

    func nearest(to p: Point) -> Point {
        var best = p, squared = Double.infinity
        func search(_ i: Int) {
            let node = nodes[i]
            guard node.box.squaredDistance(to: p) < squared else { return }
            if node.left < 0 {
                for t in triangles[node.from..<node.to] {
                    let q = t.nearest(to: p), d = dot(p - q, p - q)
                    if d < squared { (best, squared) = (q, d) }
                }
                return
            }
            let leftFirst = nodes[node.left].box.squaredDistance(to: p) < nodes[node.right].box.squaredDistance(to: p)
            search(leftFirst ? node.left : node.right)
            search(leftFirst ? node.right : node.left)
        }
        search(0)
        return best
    }

    // a line out of a closed surface goes through it an odd number of times. Two of three lines, as one can pass through
    // a side or a hole in the mesh; none is along what parts are made of
    func contains(_ p: Point) -> Bool {
        guard box.squaredDistance(to: p) == 0 else { return false }
        let first = crosses(p, Point(0.5377, 0.2319, 0.8106)), second = crosses(p, Point(-0.3109, 0.8413, 0.4421))
        return first == second ? first : crosses(p, Point(0.1931, -0.4127, -0.8902))
    }

    private func crosses(_ p: Point, _ along: Point) -> Bool {
        let inverse = 1 / along
        var odd = false
        func search(_ i: Int) {
            let node = nodes[i]
            guard node.box.isHit(from: p, inverse: inverse) else { return }
            if node.left < 0 {
                for t in triangles[node.from..<node.to] where t.crossing(p, p + along, endless: true) != nil { odd.toggle() }
            } else {
                search(node.left)
                search(node.right)
            }
        }
        search(0)
        return odd
    }
}

@inline(__always) func dot(_ a: Point, _ b: Point) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }

@inline(__always) func cross(_ a: Point, _ b: Point) -> Point {
    Point(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

// of the lines p to q and r to s
private func nearestPoints(_ p: Point, _ q: Point, _ r: Point, _ s: Point) -> (Point, Point) {
    let u = q - p, v = s - r, w = p - r
    let a = dot(u, u), b = dot(u, v), c = dot(u, w), e = dot(v, v), f = dot(v, w), det = a * e - b * b
    func along(_ x: Double) -> Double { min(max(x, 0), 1) }
    guard a > 1e-18 else { return (p, e > 1e-18 ? r + along(f / e) * v : r) }
    guard e > 1e-18 else { return (p + along(-c / a) * u, r) }
    var x = det > 1e-18 ? along((b * f - c * e) / det) : 0, y = (b * x + f) / e
    if y < 0 { (x, y) = (along(-c / a), 0) } else if y > 1 { (x, y) = (along((b - c) / a), 1) }
    return (p + x * u, r + y * v)
}
