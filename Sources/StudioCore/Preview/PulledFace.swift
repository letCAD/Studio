import Foundation

// A face of a part that is clicked to pull it out or push it in: where it is, how far a number of the code moves it, and its
// outline for when it goes alone. The browser page has the same in push-pull.js
public struct PulledFace: Sendable {
    public typealias P = SIMD3<Double>
    static let least = 0.12  // mm a face goes for one more of a number: less, and pulling it would throw the number about

    public let part: String
    public let at, out: P  // where its arrow stands, and the way that goes out of the solid
    public let point: P  // the one clicked
    public let isFlat: Bool
    public let corners: [P]  // three for each triangle
    public let rim: [(from: P, to: P)]  // the lines round it
    public let deep: Double  // how far the part goes behind it
    public var area: Double { FaceOutline.area(corners) }

    public init(_ faces: PartFaces, part: String, at point: P, triangle: Int) {
        let out = faces.normal(triangle), triangles = faces.face(triangle).triangles
        let corners = triangles.flatMap { faces.corners[3 * $0..<3 * $0 + 3] }
        (self.part, self.point, self.out, self.corners, rim) = (part, point, out, corners, FaceOutline.rim(corners))
        isFlat = Self.isFlat(triangles, faces, out)
        // the middle of a flat face, when that is on it
        let first = corners.first ?? point, middle = (corners.reduce(first, pointwiseMin) + corners.reduce(first, pointwiseMax)) / 2
        at = isFlat && Self.covers(corners, middle, out) ? middle : point
        deep = (point * out).sum() - faces.reach(out).low
    }

    private static func isFlat(_ triangles: [Int], _ faces: PartFaces, _ out: P) -> Bool {
        triangles.allSatisfy { let n = faces.normal($0); return n == P() || (n * out).sum() > 0.99999 }
    }

    // whether a point is on some triangles that face that way, or a tenth of a millimetre past them
    public static func covers(_ corners: [P], _ at: P, _ out: P) -> Bool {
        stride(from: 0, to: corners.count - 2, by: 3).contains { i in
            let v = (0..<3).map { corners[i + $0] - at }, n = SurfaceChanges.cross(v[1] - v[0], v[2] - v[0]), long = SurfaceChanges.length(n)
            guard long > 0, (n * out).sum() >= 0.9 * long, abs((v[0] * n).sum()) <= 0.1 * long else { return false }
            return (0..<3).allSatisfy { k in
                let side = v[(k + 1) % 3] - v[k]
                return (SurfaceChanges.cross(side, -v[k]) * n).sum() >= -0.1 * long * SurfaceChanges.length(side)
            }
        }
    }

    // the triangle there, of the part as it is built now
    public static func triangle(of faces: PartFaces, at: P, out: P) -> Int? {
        (0..<faces.corners.count / 3).first { covers(Array(faces.corners[3 * $0..<3 * $0 + 3]), at, out) }
    }

    // how far it goes there for one more of a number, by the nearest triangle that it was measured for. shapes: what the number changes
    public func rate(_ shapes: [SizeSpots.Shape]) -> Double? {
        guard let mine = shapes.first(where: { $0.part == part }), Self.covers(mine.corners.map(P.init), point, out) else { return nil }
        var best: Double?, near = Double.infinity
        for (i, rate) in mine.rates.enumerated() where 3 * i + 2 < mine.corners.count {
            guard let rate else { continue }
            let (a, b, c) = mine.triangle(i), n = SurfaceChanges.cross(b - a, c - a), away = (a + b + c) / 3 - point, far = SurfaceChanges.length(away)
            guard (n * out).sum() >= (isFlat ? 0.999 : 0.9) * SurfaceChanges.length(n), !isFlat || abs((away * out).sum()) <= 0.05, far < near else { continue }
            (near, best) = (far, rate)
        }
        return best.flatMap { abs($0) >= Self.least ? $0 : nil }
    }

    // how much surface a number changes, mm²
    public static func area(_ shapes: [SizeSpots.Shape]) -> Double { shapes.reduce(0) { $0 + FaceOutline.area($1.corners.map(P.init)) } }

    // the face in letCAD's words, to go alone; throws why it can't. axes: of the part, as its code makes it
    public func alone(_ faces: PartFaces, triangle: Int, axes: PartAxes) throws -> PushPullEdit.Face {
        guard isFlat else { throw ConfigError("it is round") }
        func own(_ p: P) -> P { P((p * axes.x).sum(), (p * axes.y).sum(), (p * axes.z).sum()) }
        var seen: Set<Int> = [], flat: [FaceOutline.Flat] = []
        for f in [triangle] + Array(0..<faces.corners.count / 3) where !seen.contains(f) {
            let triangles = faces.face(f).triangles
            seen.formUnion(triangles)
            guard let normal = triangles.lazy.map(faces.normal).first(where: { $0 != P() }), Self.isFlat(triangles, faces, normal) else { continue }
            var way = own(normal)
            for k in 0..<3 where abs(way[k]) < 1e-6 { way[k] = 0 }
            flat.append(.init(normal: way, corners: triangles.flatMap { faces.corners[3 * $0..<3 * $0 + 3] }.map(own)))
        }
        let all = faces.corners.map(own)
        return try FaceOutline.describe(flat, low: all.reduce(all[0], pointwiseMin), high: all.reduce(all[0], pointwiseMax))
    }
}
