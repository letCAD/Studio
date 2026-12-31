import Foundation

// The flat face a sketch is drawn on: where it is, and what names it and no other in the code. The browser page has the same in sketch.js
public struct SketchFace: Sendable {
    public typealias P = SIMD3<Double>
    public typealias Q = SIMD2<Double>
    public typealias Place = SketchEdit.Place
    private typealias Side = HoleEdit.Hole.Side

    public let add: Place?, cut: Place  // the bottom of a pocket can't always be named: then it can only be cut deeper
    public let right, up, out: P  // on the face, as letCAD's Plane has them
    public let origin: P  // its x = y = 0
    public let point: P  // the one clicked
    public let corners: [P]  // three for each triangle
    public let low, high: Q  // how far it goes
    public let deep: Double  // how far the part goes behind it
    public let snaps: [Q]  // the ends and middles of the part's straight edges on it

    private static let sides: [Side] = [.top, .bottom, .front, .back, .right, .left]

    // axes: of the part, as its code makes it
    public init(_ faces: PartFaces, at point: P, triangle: Int, axes: PartAxes) throws {
        let triangles = faces.face(triangle).triangles
        guard let normal = Self.flat(faces, triangles) else { throw ConfigError("That face is round, choose a flat one") }
        let frame = Self.frame(normal, axes)
        let corners = triangles.flatMap { faces.corners[3 * $0..<3 * $0 + 3] }
        func extent(_ points: [P], _ way: P) -> Q { points.reduce(Q(.infinity, -.infinity)) { let d = ($1 * way).sum(); return Q(min($0.x, d), max($0.y, d)) } }
        let whole = extent(faces.corners, frame.out), level = (corners[0] * frame.out).sum(), start = whole.y - level
        var around = corners
        if let side = frame.side, start < 0.05 {
            (add, cut, around) = (Place(side: side), Place(side: side), faces.corners)
        } else {
            add = Self.rule(faces, axes, triangle)
            guard let named = add ?? frame.side.map({ Place(side: $0, start: SketchShape.tidy(start)) }) else { throw ConfigError("Studio can't tell that face from the others like it in the code, draw it there") }
            cut = named
            if add == nil { around = faces.corners }
        }
        let (w, h) = (extent(around, frame.right), extent(around, frame.up)), middle = Q((w.x + w.y) / 2, (h.x + h.y) / 2)
        let origin = frame.right * middle.x + frame.up * middle.y + frame.out * level
        let (x, y) = (extent(corners, frame.right), extent(corners, frame.up))
        (right, up, out, self.origin, self.point, self.corners) = (frame.right, frame.up, frame.out, origin, point, corners)
        (low, high, deep) = (Q(x.x, y.x) - middle, Q(x.y, y.y) - middle, level - whole.x)

        var snaps: [Q] = []
        func snap(_ p: P) {
            let q = SketchShape.tidy(Q(((p - origin) * frame.right).sum(), ((p - origin) * frame.up).sum()))
            if !snaps.contains(where: { SketchShape.far($0, q) < 0.01 }) { snaps.append(q) }
        }
        for line in faces.lines where snaps.count < 400 {
            guard let a = line.first, let b = line.last, [a, b].allSatisfy({ abs((($0 - origin) * frame.out).sum()) < 0.01 }) else { continue }
            [a, b].forEach(snap)
            if line.count == 2 { snap((a + b) / 2) }
        }
        self.snaps = snaps
    }

    public func flatten(_ p: P) -> Q { Q(((p - origin) * right).sum(), ((p - origin) * up).sum()) }
    public func solid(_ q: Q, _ far: Double = 0) -> P { origin + right * q.x + up * q.y + out * far }

    // which way a face looks, nil when it is round
    private static func flat(_ faces: PartFaces, _ triangles: [Int]) -> P? {
        guard let out = triangles.lazy.map(faces.normal).first(where: { $0 != P() }) else { return nil }
        return triangles.allSatisfy { let n = faces.normal($0); return n == P() || (n * out).sum() > 0.9999 } ? out : nil
    }

    private static func own(_ way: P, _ axes: PartAxes) -> P { P((way * axes.x).sum(), (way * axes.y).sum(), (way * axes.z).sum()) }

    // right and up on a face that looks that way
    private static func frame(_ out: P, _ axes: PartAxes) -> (side: Side?, right: P, up: P, out: P) {
        if let side = sides.first(where: { (axes.ways($0).out * out).sum() > 0.999999 }) { let ways = axes.ways(side); return (side, ways.right, ways.up, ways.out) }
        let n = own(out, axes), tall = P(0, 0, 1) - n * n.z, up = tall / SurfaceChanges.length(tall), right = SurfaceChanges.cross(up, n)
        func onModel(_ d: P) -> P { axes.x * d.x + axes.y * d.y + axes.z * d.z }
        return (nil, onModel(right), onModel(up), out)
    }

    // what names that face and no other: the way it looks, and of several the one furthest to a side
    private static func rule(_ faces: PartFaces, _ axes: PartAxes, _ triangle: Int) -> Place? {
        struct Flat { let facing, center: P }
        var seen: Set<Int> = [], all: [Flat] = [], mine: Flat?
        for f in [triangle] + Array(0..<faces.corners.count / 3) where !seen.contains(f) {
            let triangles = faces.face(f).triangles
            seen.formUnion(triangles)
            guard let out = flat(faces, triangles) else { continue }
            let points = triangles.flatMap { faces.corners[3 * $0..<3 * $0 + 3] }.map { own($0, axes) }
            all.append(Flat(facing: own(out, axes), center: (points.reduce(points[0], pointwiseMin) + points.reduce(points[0], pointwiseMax)) / 2))
            if f == triangle { mine = all.last }
        }
        guard let mine else { return nil }
        func isSloped(_ f: Flat) -> Bool { abs(f.facing.z) > 1e-4 && abs(f.facing.z) < 1 - 1e-4 }
        if isSloped(mine), all.filter(isSloped).count == 1 { return Place() }
        let most = (0..<3).map { abs(mine.facing[$0]) }.max()!, side = sides.first { (PartAxes.model.ways($0).out * mine.facing).sum() > 0.999999 }
        func place(_ at: [Side]? = nil) -> Place { side.map { Place(looks: $0, at: at) } ?? Place(facing: (0..<3).map { abs(mine.facing[$0]) < 1e-5 ? 0 : mine.facing[$0] / most }, at: at) }
        func furthest(_ some: [Flat], _ side: Side) -> [Flat] {
            let way = PartAxes.model.ways(side).out, at = (mine.center * way).sum()
            return some.allSatisfy { ($0.center * way).sum() < at + 1e-3 } ? some.filter { ($0.center * way).sum() > at - 0.05 } : some
        }
        let same = all.filter { ($0.facing * mine.facing).sum() > 0.99999 }
        if same.count == 1 { return place() }
        if let a = sides.first(where: { furthest(same, $0).count == 1 }) { return place([a]) }
        for a in sides { for b in sides where furthest(furthest(same, a), b).count == 1 { return place([a, b]) } }
        return nil
    }
}
