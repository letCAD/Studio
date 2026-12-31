import Foundation

// A flat face of the model in letCAD's words: its outline as a Circle, a Rectangle, a Slot or its lines and arcs, and the rule
// that takes it among the others. The browser page has the same in face.js
public enum FaceOutline {
    public typealias P = SIMD3<Double>
    typealias Q = SIMD2<Double>
    typealias Shape = PushPullEdit.Face.Shape
    typealias Side = HoleEdit.Hole.Side

    // a flat face of the part, in its code's own axes. corners: three for each triangle
    struct Flat { let normal: P, corners: [P] }

    static let sides: [(side: Side, way: P)] = [(.top, P(0, 0, 1)), (.bottom, P(0, 0, -1)), (.front, P(0, -1, 0)), (.back, P(0, 1, 0)), (.left, P(-1, 0, 0)), (.right, P(1, 0, 0))]

    // MARK: - the face among the others

    // The first of the flat faces, `by` still 0. low and high: of the part
    static func describe(_ faces: [Flat], low: P, high: P) throws -> PushPullEdit.Face {
        struct Seen { let normal, u, v: P; let middle: Q; let far: Double; let center: P }
        let seen = faces.map { face -> Seen in
            let (u, v) = frame(face.normal), flat = face.corners.map { Q(dot($0, u), dot($0, v)) }, (low, high) = bounds(flat)
            let middle = (low + high) / 2, far = dot(face.corners[0], face.normal)
            return Seen(normal: face.normal, u: u, v: v, middle: middle, far: far, center: u * middle.x + v * middle.y + face.normal * far)
        }
        let mine = seen[0], normal = mine.normal, side = sides.first { dot($0.way, normal) > 1 - 1e-6 }?.side
        guard let loops = outlines(faces[0].corners, mine.u, mine.v), !loops.isEmpty else { throw ConfigError("its outline touches itself") }
        func drawn(from middle: Q) -> [Shape]? {
            let shapes = loops.compactMap { shape($0.map { $0 - middle }) }
            return shapes.count == loops.count ? shapes : nil
        }
        guard let shapes = drawn(from: mine.middle) else { throw ConfigError("its outline is too curved to write") }
        func face(_ shapes: [Shape]) -> PushPullEdit.Face { .init(by: 0, shape: shapes[0], openings: shapes.count > 1 ? Array(shapes[1...]) : nil) }

        // what takes it from all the faces of the part
        let rule = Result { () throws -> PushPullEdit.Face in
            var face = face(shapes)
            let same = seen.indices.filter { dot(seen[$0].normal, normal) > 1 - 1e-6 }
            func slopes(_ n: P) -> Bool { abs(n.z) > 1e-6 && abs(n.z) < 1 - 1e-6 }
            if side == nil, slopes(normal), seen.filter({ slopes($0.normal) }).count == 1 { face.sloped = true; return face }
            if let side { face.facing = side } else { face.direction = [normal.x, normal.y, normal.z].map { rounded($0, 1000) } }
            if same.count == 1 { return face }
            if let at = sides.first(where: { s in same.allSatisfy { $0 == 0 || dot(seen[$0].center, s.way) < dot(mine.center, s.way) - 0.01 } }) { face.at = at.side; return face }
            let own = area(faces[0].corners), next = same.dropFirst().map { area(faces[$0].corners) }.max()!
            guard own > 1.2 * next else { throw ConfigError("letCAD has no rule that tells it from the others") }
            face.over = between(next, own)
            return face
        }
        // the furthest one is on that side of the part, whose middle its outline is measured from
        func corner(_ way: P, _ most: Bool) -> Double { (0..<3).reduce(0) { $0 + way[$1] * ((way[$1] > 0) == most ? high[$1] : low[$1]) } }
        if let side, corner(normal, true) - mine.far < 0.002 {
            let there = drawn(from: Q((corner(mine.u, true) + corner(mine.u, false)) / 2, (corner(mine.v, true) + corner(mine.v, false)) / 2))
            // where the part ends in a curve, its middle is only as exact as the mesh: the rule's is better then
            if let there, !there.contains(where: rough) || shapes.contains(where: rough) || (try? rule.get()) == nil {
                var face = face(there)
                face.on = side
                return face
            }
        }
        return try rule.get()
    }

    // right and up on a plane that faces that way, as letCAD's Plane has them
    static func frame(_ n: P) -> (u: P, v: P) {
        let up = abs(n.z) > 1 - 1e-9 ? P(0, n.z > 0 ? 1 : -1, 0) : unit(P(0, 0, 1) - n * n.z)
        return (SurfaceChanges.cross(up, n), up)
    }

    // MARK: - its lines

    // the sides of the triangles that no other shares, each the way it goes round the face
    static func rim(_ corners: [P]) -> [(from: P, to: P)] {
        struct Edge: Hashable { let from, to: P }
        let edges = stride(from: 0, to: corners.count - 2, by: 3).flatMap { i in [(0, 1), (1, 2), (2, 0)].map { Edge(from: corners[i + $0], to: corners[i + $1]) } }
        let all = Set(edges)
        return edges.filter { !all.contains(Edge(from: $0.to, to: $0.from)) }.map { ($0.from, $0.to) }
    }

    // the lines round some triangles of a plane, the outer one first, in its u and v; nil when two of them meet in a point
    static func outlines(_ corners: [P], _ u: P, _ v: P) -> [[Q]]? {
        var next: [P: P] = [:]
        let rim = rim(corners)
        for edge in rim { guard next.updateValue(edge.to, forKey: edge.from) == nil else { return nil } }
        var loops: [[Q]] = []
        for (first, _) in rim where next[first] != nil {
            var loop: [Q] = [], at = first
            repeat {
                guard let to = next.removeValue(forKey: at) else { return nil }  // it isn't closed
                loop.append(Q(dot(at, u), dot(at, v)))
                at = to
            } while at != first
            loops.append(straightened(loop))
        }
        func area(_ loop: [Q]) -> Double { abs(loop.indices.reduce(0) { $0 + cross(loop[$1], loop[($1 + 1) % loop.count]) / 2 }) }
        return loops.filter { $0.count > 2 }.sorted { area($0) > area($1) }
    }

    // without the points on a straight side
    private static func straightened(_ loop: [Q]) -> [Q] {
        let n = loop.count
        return loop.indices.filter { i in
            let a = loop[(i + n - 1) % n], c = loop[(i + 1) % n], long = length(c - a)
            return long == 0 || abs(cross(c - a, loop[i] - a)) / long > 5e-4
        }.map { loop[$0] }
    }

    // MARK: - what letCAD draws such a line with, nil for a curve that is none of them

    static func shape(_ loop: [Q]) -> Shape? {
        let (low, high) = bounds(loop), at = (low + high) / 2, size = high - low
        if loop.count >= 8 {
            // the circle through three of them
            let a = loop[0], b = loop[loop.count / 3], c = loop[2 * loop.count / 3]
            let d = 2 * (a.x * (b.y - c.y) + b.x * (c.y - a.y) + c.x * (a.y - b.y)), (qa, qb, qc) = ((a * a).sum(), (b * b).sum(), (c * c).sum())
            let o = Q((qa * (b.y - c.y) + qb * (c.y - a.y) + qc * (a.y - b.y)) / d, (qa * (c.x - b.x) + qb * (a.x - c.x) + qc * (b.x - a.x)) / d), r = length(a - o)
            if loop.indices.allSatisfy({ length(loop[($0 + 1) % loop.count] - loop[$0]) < r && abs(length(loop[$0] - o) - r) < 0.003 }) {
                return Shape(.circle, at: tidy(o), width: tidy(2 * r))
            }
        }
        // its straight sides along x and y
        let on = [0, 1].map { i in loop.filter { high[1 - i] - $0[1 - i] < 5e-4 }.map { $0[i] } }, straight = on.map { $0.max()! - $0.min()! }
        // the round ends of a slot may have no point at their very end
        if let long = [0, 1].first(where: { straight[$0] > 0.01 && straight[1 - $0] <= 0.01 }) {
            let end = straight[long] / 2, r = size[1 - long] / 2
            var middle = at
            middle[long] = (on[long].max()! + on[long].min()!) / 2
            if loop.count >= 8, loop.allSatisfy({ abs(length(Q(max(abs($0[long] - middle[long]) - end, 0), $0[1 - long] - middle[1 - long])) - r) < 0.01 }) {
                var slot = Shape(.slot, at: tidy(middle), width: tidy(straight[long] + 2 * r), height: tidy(2 * r))
                slot.upright = long == 1
                return slot
            }
        } else if straight[0] > 0.01 {
            let r = (size.x - straight[0]) / 2, half = size / 2 - r
            func off(_ p: Q) -> Double {
                let d = Q(abs(p.x - at.x), abs(p.y - at.y)) - half
                return length(Q(max(d.x, 0), max(d.y, 0))) + min(d.max(), 0) - r
            }
            if r < 0.005 ? loop.count == 4 : loop.count >= 12, loop.allSatisfy({ abs(off($0)) < 0.01 }) {
                var rectangle = Shape(.rectangle, at: tidy(at), width: tidy(size.x), height: tidy(size.y))
                if r >= 0.005 { rectangle.radius = tidy(r) }
                return rectangle
            }
        }
        return path(loop)
    }

    private struct Step { let to: Q; var angle = 0.0, through: Q? }  // through: a point on the way, of an arc

    // lines and arcs. A curve is meshed as short sides of one length that each turn as much: an arc. Other curves are none of them
    private static func path(_ loop: [Q]) -> Shape? {
        let n = loop.count, side = loop.indices.map { loop[($0 + 1) % n] - loop[$0] }, long = side.map(length)
        // how much it turns at each point, to the left
        let turn = loop.indices.map { i in atan2(cross(side[(i + n - 1) % n], side[i]), (side[(i + n - 1) % n] * side[i]).sum()) }
        // whether the sides before and after a point are of one arc
        func bends(_ i: Int) -> Bool { abs(turn[i]) < 0.55 && abs(long[(i + n - 1) % n] - long[i]) < 0.002 + 0.01 * long[i] }
        func same(_ i: Int, _ j: Int) -> Bool { bends(i) && bends(j) && abs(turn[i] - turn[j]) < 0.01 + 0.03 * abs(turn[i]) }
        guard let first = loop.indices.first(where: { !bends($0) }) else { return nil }
        func at(_ i: Int) -> Int { (first + i) % n }
        var steps: [(step: Step, end: Int)] = [], k = 0
        while k < n {
            var end = k + 1
            if end < n, bends(at(end)) {
                end += 1
                while end < n, same(at(end - 1), at(end)) { end += 1 }
            }
            let from = loop[at(k)], to = loop[at(end)]
            if end - k == 1 {
                steps.append((Step(to: to), at(end)))
            } else {
                // the middle of the arc, on it and not on a side of its mesh: across the chord, by the angle it turns
                let angle = turn[at(k + 1)] * Double(end - k), way = to - from
                steps.append((Step(to: to, angle: angle, through: (from + to) / 2 + Q(way.y, -way.x) * (tan(angle / 4) / 2)), at(end)))
            }
            k = end
        }
        guard steps.count <= 24 else { return nil }
        // between two lines there is a corner, or it is a curve that was cut in pieces
        for (i, s) in steps.enumerated() where s.step.through == nil && steps[(i + 1) % steps.count].step.through == nil && abs(turn[s.end]) < 0.15 { return nil }
        let all = steps.map(\.step)
        var shape = Shape(.corners)
        guard let last = all.lastIndex(where: { $0.through == nil }) ?? all.indices.last, all.contains(where: { $0.through != nil }) else {
            shape.points = loop.map(tidy).map { [$0.x, $0.y] }
            return shape
        }
        if let rounded = roundedCorners(all) { return rounded }
        // a line comes last where there is one: letCAD draws that by itself
        let order = all[(last + 1)...] + all[...last]
        shape.kind = .path
        shape.points = ([order.last!.to] + order.flatMap { [$0.through, $0.to].compactMap { $0 } }).map { [rounded($0.x, 1000), rounded($0.y, 1000)] }
        shape.arcs = order.map { $0.through != nil }
        return shape
    }

    // straight sides whose arcs only round the corner between two of them: those corners, with the radius of each. Exact where the
    // points of an arc are not
    private static func roundedCorners(_ steps: [Step]) -> Shape? {
        let n = steps.count
        var shape = Shape(.corners), points: [Q] = [], radii: [Double] = []
        for (i, s) in steps.enumerated() {
            let next = steps[(i + 1) % n]
            guard s.through != nil else {
                if next.through == nil { points.append(s.to); radii.append(0) }
                continue
            }
            let before = steps[(i + n - 1) % n], a = steps[(i + 2 * n - 2) % n].to, b = before.to, c = s.to
            guard before.through == nil, next.through == nil, abs(s.angle) <= 3 else { return nil }
            let u = unit(b - a), w = unit(next.to - c), sine = cross(u, w)
            guard abs(atan2(sine, (u * w).sum()) - s.angle) <= 0.02 else { return nil }
            points.append(b + u * (cross(c - b, w) / sine))
            radii.append(tidy(length(c - b) / 2 / abs(sin(s.angle / 2))))
        }
        (shape.points, shape.radii) = (points.map(tidy).map { [$0.x, $0.y] }, radii)
        return shape
    }

    // MARK: - numbers

    static func area(_ corners: [P]) -> Double {
        stride(from: 0, to: corners.count - 2, by: 3).reduce(0) { $0 + SurfaceChanges.length(SurfaceChanges.cross(corners[$1 + 1] - corners[$1], corners[$1 + 2] - corners[$1])) / 2 }
    }
    // a round number between two
    private static func between(_ low: Double, _ high: Double) -> Double {
        for digits in 1...6 {
            if let n = Double(String(format: "%.\(digits)g", (low * high).squareRoot())), n > 1.05 * low, n < high / 1.05 { return n }
        }
        return (low * high).squareRoot()
    }
    // whether it needs more than hundredths
    private static func rough(_ shape: Shape) -> Bool {
        ([shape.x, shape.y, shape.width, shape.height] + (shape.points ?? []).flatMap { $0 }).contains { abs($0 * 100 - ($0 * 100).rounded()) > 0.01 }
    }
    private static func rounded(_ value: Double, _ parts: Double) -> Double { (value * parts).rounded() / parts + 0 }  // no -0
    // what the mesh's rounding left goes, so 19.9998 is 20
    private static func tidy(_ value: Double) -> Double {
        let near = rounded(value, 100)
        return abs(near - value) < 0.002 ? near : rounded(value, 1000)
    }
    private static func tidy(_ p: Q) -> Q { Q(tidy(p.x), tidy(p.y)) }
    private static func bounds(_ points: [Q]) -> (low: Q, high: Q) { (points.reduce(points[0], pointwiseMin), points.reduce(points[0], pointwiseMax)) }
    private static func dot(_ a: P, _ b: P) -> Double { (a * b).sum() }
    private static func unit(_ a: P) -> P { a / SurfaceChanges.length(a) }
    private static func unit(_ a: Q) -> Q { a / length(a) }
    private static func length(_ a: Q) -> Double { (a * a).sum().squareRoot() }
    private static func cross(_ a: Q, _ b: Q) -> Double { a.x * b.y - a.y * b.x }
}

extension PushPullEdit.Face.Shape {
    init(_ kind: Kind, at: SIMD2<Double> = .zero, width: Double = 0, height: Double = 0) {
        (self.kind, x, y, self.width, self.height) = (kind, at.x, at.y, width, height)
    }
}
