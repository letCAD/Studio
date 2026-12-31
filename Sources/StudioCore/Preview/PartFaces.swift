import Foundation

// The faces and lines of a part's mesh, to click on: the lines round each face, and the outer flat sides that a hollow can
// leave open. The browser page has the same in edge-tools.js
public final class PartFaces {
    public typealias P = SIMD3<Double>

    public struct Face { public var lines: Set<Int> = [], triangles: [Int] = [] }  // lines: the sharp ones round it
    // all the flat faces as far out that way, as `.top` means
    public struct Side {
        public let triangles: [Int]
        public let points: [P]  // one inside each face
        public let normal: P
        public var key: Int { triangles[0] }
    }

    public let lines: [[P]]
    public let size: P
    public let corners: [P]  // three for each triangle
    private var sides: [[UInt64]] = [], beside: [UInt64: [Int]] = [:]
    private var walls: [UInt64: Int] = [:]  // side of a triangle: the line it is on, or -1 for one between smooth faces
    private var faces: [Int: Int] = [:], found: [Face] = [], outer: [Int: Side?] = [:]

    // corners: three for each triangle; sharp and smooth: x, y, z of each point along a line
    public init(corners: [SIMD3<Float>], sharp: [[Float]], smooth: [[Float]] = []) {
        self.corners = corners.map(P.init)
        func points(_ line: [Float]) -> [P] { stride(from: 0, to: line.count - 2, by: 3).map { P(Double(line[$0]), Double(line[$0 + 1]), Double(line[$0 + 2])) } }
        lines = sharp.map(points)
        let first = self.corners.first ?? P()
        size = self.corners.reduce(first) { pointwiseMax($0, $1) } - self.corners.reduce(first) { pointwiseMin($0, $1) }

        // points of the mesh and of the lines are the same but for rounding
        var cells: [SIMD3<Int>: [Int]] = [:], known: [P] = []
        func id(_ p: P) -> Int {
            let cell = SIMD3<Int>(p / 0.01, rounding: .down)
            for x in -1...1 {
                for y in -1...1 {
                    for z in -1...1 {
                        for n in cells[cell &+ SIMD3(x, y, z)] ?? [] where abs(known[n] - p).max() < 0.002 { return n }
                    }
                }
            }
            cells[cell, default: []].append(known.count)
            known.append(p)
            return known.count - 1
        }
        func between(_ a: Int, _ b: Int) -> UInt64 { UInt64(min(a, b)) << 32 | UInt64(max(a, b)) }
        func wall(_ line: [P], _ n: Int) {
            let ids = line.map(id)
            for (a, b) in zip(ids, ids.dropFirst()) { walls[between(a, b)] = n }
        }
        for line in smooth { wall(points(line), -1) }
        for (n, line) in lines.enumerated() { wall(line, n) }
        for f in 0..<corners.count / 3 {
            let v = (0..<3).map { id(self.corners[3 * f + $0]) }
            sides.append([between(v[0], v[1]), between(v[1], v[2]), between(v[2], v[0])])
            for side in sides[f] { beside[side, default: []].append(f) }
        }
    }

    // out of the solid
    public func normal(_ triangle: Int) -> P {
        let way = facing(triangle), long = SurfaceChanges.length(way)
        return long > 0 ? way / long : P()
    }

    private func facing(_ f: Int) -> P { SurfaceChanges.cross(corners[3 * f + 1] - corners[3 * f], corners[3 * f + 2] - corners[3 * f]) }

    // from where to where the part goes that way
    public func reach(_ way: P) -> (low: Double, high: Double) {
        corners.reduce((.infinity, -.infinity)) { reach, p in
            let d = (p * way).sum()
            return (min(reach.0, d), max(reach.1, d))
        }
    }

    // how far along a line its surface is crossed, from near to far. On an edge both triangles count
    func crossings(from start: P, along way: P) -> [Double] {
        stride(from: 0, to: corners.count - 2, by: 3).compactMap { i -> Double? in
            let a = corners[i + 1] - corners[i], b = corners[i + 2] - corners[i], h = SurfaceChanges.cross(way, b), det = (a * h).sum()
            guard abs(det) > 1e-12 else { return nil }
            let s = start - corners[i], u = (s * h).sum() / det, q = SurfaceChanges.cross(s, a), v = (way * q).sum() / det, t = (b * q).sum() / det
            return u >= -1e-9 && v >= -1e-9 && u + v <= 1 + 1e-9 && t > 0 ? t : nil
        }.sorted()
    }

    public func face(_ triangle: Int) -> Face {
        if let n = faces[triangle] { return found[n] }
        guard sides.indices.contains(triangle) else { return Face() }
        var face = Face(triangles: [triangle]), stack = [triangle]
        faces[triangle] = found.count
        while let f = stack.popLast() {
            for side in sides[f] {
                if let line = walls[side] {
                    if line >= 0 { face.lines.insert(line) }
                    continue
                }
                for next in beside[side]! where faces[next] == nil {
                    faces[next] = found.count
                    face.triangles.append(next)
                    stack.append(next)
                }
            }
        }
        found.append(face)
        return face
    }

    // what a click takes: the line that near, or those round the face
    public func lines(at point: P, triangle: Int, reach: Double) -> Set<Int> {
        var best = reach, near: Int?
        for (n, line) in lines.enumerated() {
            for (a, b) in zip(line, line.dropFirst()) {
                let way = b - a, long = (way * way).sum(), t = long > 0 ? min(max(((point - a) * way).sum() / long, 0), 1) : 0
                let away = SurfaceChanges.length(a + way * t - point)
                if away < best { (best, near) = (away, n) }
            }
        }
        return near.map { [$0] } ?? face(triangle).lines
    }

    // a point on it, by which letCAD finds the same one
    public func middle(ofLine n: Int) -> P {
        let line = lines[n]
        return line.count > 2 ? line[line.count / 2] : (line[0] + line[line.count - 1]) / 2
    }

    // the outer flat side a triangle is in; nil for a face that is round, or that the part goes past
    public func side(_ triangle: Int) -> Side? {
        if let known = outer[triangle] { return known }
        guard sides.indices.contains(triangle) else { return nil }
        let normal = self.normal(triangle)
        func out(_ p: P) -> Double { (p * normal).sum() }
        let far = out(corners[3 * triangle])
        var flat = normal != P() && corners.allSatisfy { out($0) < far + 0.002 }, triangles: [Int] = [], points: [P] = []
        if flat { triangles = sides.indices.filter { f in (0..<3).allSatisfy { abs(out(corners[3 * f + $0]) - far) < 0.002 } && out(facing(f)) > 0 } }
        let inside = Set(triangles)
        var seen: Set<Int> = []
        for f in triangles where !seen.contains(f) {
            let own = face(f).triangles
            seen.formUnion(own)
            flat = flat && own.allSatisfy(inside.contains)  // else it curves away
            let widest = own.max { SurfaceChanges.length(facing($0)) < SurfaceChanges.length(facing($1)) }!
            points.append((corners[3 * widest] + corners[3 * widest + 1] + corners[3 * widest + 2]) / 3)
        }
        let side = flat && !triangles.isEmpty ? Side(triangles: triangles, points: points, normal: normal) : nil
        for f in side?.triangles ?? [triangle] { outer[f] = .some(side) }
        return side
    }

    // how thick a wall can get before two of them meet, with these sides open
    public func thickest(open: [Side]) -> Double {
        (0..<3).map { axis in size[axis] / Double(max(0, 2 - open.filter { abs($0.normal[axis]) > 0.999 }.count)) }.min()!
    }

    // the sides in the words of `.hollow(open:)`, in its order; nil when one has no word there
    public static func open(_ rules: [String]) -> String? {
        let words = [".top", ".bottom", ".front", ".back", ".left", ".right"], names = words.filter(rules.contains)
        guard !names.isEmpty, rules.allSatisfy(words.contains) else { return nil }
        return names.count == 1 ? names[0] : "[\(names.joined(separator: ", "))]"
    }
}

private func abs(_ a: SIMD3<Double>) -> SIMD3<Double> { pointwiseMax(a, -a) }
