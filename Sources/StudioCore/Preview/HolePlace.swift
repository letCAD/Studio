import Foundation

// Where a hole goes on a part that is clicked, and how deep it has to be: the numbers that HoleEdit writes. The browser page has
// the same in hole.js

// which way a part's own right, back and up go on the model, as it may be turned there
public struct PartAxes: Sendable, Equatable {
    public typealias P = SIMD3<Double>
    public let x, y, z: P
    public static let model = PartAxes(x: P(1, 0, 0), y: P(0, 1, 0), z: P(0, 0, 1))

    // a side as letCAD draws on it, seen from outside: right, up, and out of the solid
    public func ways(_ side: HoleEdit.Hole.Side) -> (right: P, up: P, out: P) {
        switch side {
        case .top: (x, y, z)
        case .bottom: (x, -y, -z)
        case .front: (x, z, -y)
        case .back: (-x, z, y)
        case .right: (y, z, x)
        case .left: (-y, z, -x)
        }
    }

    // ask: the rule for the outer side with those points, such as `.top`. nil when it can't be told
    public static func find(_ faces: PartFaces, mirrors: Bool, isolation: isolated (any Actor)? = #isolation, ask: ([P]) async throws -> String) async throws -> PartAxes? {
        var furthest: [SIMD3<Int>: (triangle: Int, far: Double)] = [:], order: [SIMD3<Int>] = []
        for f in 0..<faces.corners.count / 3 {
            let way = faces.normal(f), key = SIMD3<Int>(way * 500, rounding: .toNearestOrAwayFromZero), far = (way * faces.corners[3 * f]).sum()
            if furthest[key] == nil { order.append(key) }
            if furthest[key].map({ $0.far < far }) ?? true { furthest[key] = (f, far) }
        }
        var found: [Character: P] = [:], tried: [P] = []
        for key in order where found.count < (mirrors ? 3 : 2) {
            // of two opposite sides one is enough, and of the others only those square to it
            guard let side = faces.side(furthest[key]!.triangle), !tried.contains(where: { abs(($0 * side.normal).sum()) > 1e-3 }) else { continue }
            let axis: (Character, Double)
            switch try await ask(side.points) {
            case ".right": axis = ("x", 1)
            case ".left": axis = ("x", -1)
            case ".back": axis = ("y", 1)
            case ".front": axis = ("y", -1)
            case ".top": axis = ("z", 1)
            case ".bottom": axis = ("z", -1)
            default: continue
            }
            tried.append(side.normal)
            found[axis.0] = side.normal * axis.1
        }
        switch (found["x"], found["y"], found["z"]) {
        case (let x?, let y?, let z?): return PartAxes(x: x, y: y, z: z)
        case (nil, let y?, let z?): return PartAxes(x: SurfaceChanges.cross(y, z), y: y, z: z)
        case (let x?, nil, let z?): return PartAxes(x: x, y: SurfaceChanges.cross(z, x), z: z)
        case (let x?, let y?, nil): return PartAxes(x: x, y: y, z: SurfaceChanges.cross(x, y))
        // a round part has only its ends: it is taken to stand as it was made when they do
        case (let x?, nil, nil): return (x * model.x).sum() > 0.999 ? model : nil
        case (nil, let y?, nil): return (y * model.y).sum() > 0.999 ? model : nil
        case (nil, nil, let z?): return (z * model.z).sum() > 0.999 ? model : nil
        case (nil, nil, nil): return nil
        }
    }
}

public struct HolePlace {
    public typealias P = SIMD3<Double>
    public typealias Hole = HoleEdit.Hole
    public enum Deep: Sendable, Equatable { case wall, all, mm(Double) }

    public let side: Hole.Side
    public let right, up, out: P
    public let low, high: P  // of the part, along those
    public let near: Double  // how far the surface is under the side
    public private(set) var x = 0.0, y = 0.0  // from the middle of the side
    private let faces: PartFaces

    // the side that faces most as the triangle clicked. name: of the part, to say what is wrong
    public init(_ faces: PartFaces, at point: P, triangle: Int, axes: PartAxes, name: String) throws {
        let normal = faces.normal(triangle)
        func faced(_ side: Hole.Side) -> Double { (axes.ways(side).out * normal).sum() }
        side = [Hole.Side.top, .bottom, .front, .back, .right, .left].reduce(.top) { faced($1) > faced($0) ? $1 : $0 }
        let ways = axes.ways(side)
        (right, up, out) = ways
        if faced(side) < 0.999, faces.face(triangle).triangles.allSatisfy({ (faces.normal($0) * normal).sum() > 0.9999 }) {
            throw ConfigError("That face is sloped, cut it in the code with .cut(onFace: .sloped)")
        }
        let (w, h, d) = (faces.reach(right), faces.reach(up), faces.reach(out))
        (low, high) = (P(w.low, h.low, d.low), P(w.high, h.high, d.high))
        (near, self.faces) = (high.z - (point * out).sum(), faces)
        (x, y) = across(point)
        if let first = walls(x, y).first?.from, first < near - 0.1 { throw ConfigError("Something of \(name) is in front of that face, and would be cut too") }
    }

    // from the middle of the side
    public func across(_ point: P) -> (x: Double, y: Double) { ((point * right).sum() - (low.x + high.x) / 2, (point * up).sum() - (low.y + high.y) / 2) }

    // down: into the solid
    public func point(_ x: Double, _ y: Double, _ down: Double) -> P { right * ((low.x + high.x) / 2 + x) + up * ((low.y + high.y) / 2 + y) + out * (high.z - down) }

    // where x and y are measured from
    public func origin(_ from: Hole.Origin) -> (x: Double, y: Double) {
        let w = (high.x - low.x) / 2, h = (high.y - low.y) / 2
        return switch from { case .center: (0, 0); case .bottom: (0, -h); case .top: (0, h); case .left: (-w, 0); case .right: (w, 0) }
    }

    // there or near it: in the middle, or at a half millimetre from where it is measured
    public mutating func move(_ x: Double, _ y: Double, near: Double, from: Hole.Origin) {
        let origin = origin(from)
        func snap(_ d: Double, _ from: Double, _ half: Double) -> Double { abs(d) < near ? 0 : min(max(((d - from) * 2).rounded() / 2 + from, -half), half) }
        (self.x, self.y) = (snap(x, origin.x, (high.x - low.x) / 2), snap(y, origin.y, (high.y - low.y) / 2))
    }

    // exactly there
    public mutating func put(x: Double, y: Double) { (self.x, self.y) = (x, y) }

    // where the solid starts and ends under a place, one pair for each wall
    func walls(_ x: Double, _ y: Double) -> [(from: Double, to: Double)] {
        let start = point(x, y, -1)
        let ends = faces.crossings(from: start, along: -out).map { $0 - 1 }.reduce(into: [Double]()) { if $0.last.map({ $0 + 1e-3 }) ?? -.infinity < $1 { $0.append($1) } }
        return (0..<ends.count / 2).map { (ends[2 * $0], ends[2 * $0 + 1]) }
    }

    // what the code says of the depth, from the walls under the middle of the hole and round it; nil without one
    public func depth(_ deep: Deep, of hole: Hole, _ look: HoleEdit.Look) -> Hole.Depth? {
        let through: Hole.Depth = look.hollows ? .all : .usual
        switch deep {
        case .all: return through
        case .mm(let deep): return deep > 0 ? .mm((near > 0.05 ? near : 0) + deep) : nil
        case .wall:
            let round = hole.outline, step = max(1, (round.count + 11) / 12)
            let under = ([(0, 0)] + stride(from: 0, to: round.count, by: step).map { (round[$0].x, round[$0].y) }).map { walls(x + $0.0 * 0.98, y + $0.1 * 0.98) }.filter { !$0.isEmpty }
            guard let end = under.map({ $0[0].to }).max(), let thin = under.map({ $0[0].to - $0[0].from }).min() else { return through }
            if look.hollow, end < thin + 0.9 { return .usual }  // a cut goes 1 mm further than the wall of a hollow
            guard let next = under.compactMap({ $0.dropFirst().first?.from }).min(), next > end else { return through }
            return .mm(((end + min(1, (next - end) / 2)) * 10 - 1e-6).rounded(.up) / 10)
        }
    }
}

extension HoleEdit.Hole {
    // letCAD's Parts: ISO 273's normal clearance for a screw, and a USB-C receptacle with 0.25 mm round it
    public static let screws: [(size: Double, clearance: Double)] = [(2, 2.4), (2.5, 2.9), (3, 3.4), (4, 4.5), (5, 5.5), (6, 6.6), (8, 9)]
    public static let port = (width: 9.44, height: 3.76)

    // round it, from its middle
    public var outline: [SIMD2<Double>] {
        let h = kind == .circle || kind == .screw ? width : height ?? width
        guard width > 0, h > 0 else { return [] }
        var points = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { SIMD2($0 * width / 2, $1 * h / 2) }
        if kind != .rectangle {
            let r = h / 2, straight = max(0, width / 2 - r)
            points = (0...48).map { i in
                let a = Double(i - 12) * .pi / 24
                return SIMD2((i <= 24 ? straight : -straight) + r * cos(a), r * sin(a))
            }
        }
        return upright ? points.map { SIMD2(-$0.y, $0.x) } : points
    }
}
