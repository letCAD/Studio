import Foundation

// Where the name of a size goes on the model: places on the surfaces it changes, and the whole length it stands for, to draw
// an arrow along. Worked out from what SurfaceChanges found. The browser page has the same in size-labels.js
public enum SizeSpots {
    public typealias P = SIMD3<Double>

    // the surfaces of a part that a size changes
    public struct Shape: Sendable {
        public let part: String
        public let corners: [SIMD3<Float>]  // three for each triangle
        public let rates: [Double?]  // mm each triangle goes outwards when the size is one more
        public init(part: String, corners: [SIMD3<Float>], rates: [Double?]) { (self.part, self.corners, self.rates) = (part, corners, rates) }

        func triangle(_ i: Int) -> (P, P, P) { (P(corners[3 * i]), P(corners[3 * i + 1]), P(corners[3 * i + 2])) }
    }

    public struct Spot: Sendable, Equatable {
        public let part: String
        public let at, out: P  // out: away from the material
        public let rate: Double?  // where the surface can be pulled by the size
    }

    static let cell = 3.0  // mm: the surfaces are looked at in cubes this large
    static let least = 0.12  // mm a surface goes out for one more of the size: less, and pulling it would throw the size about

    // for each size, those that the fewest others change first
    public static func find(_ sizes: [[Shape]]) -> [[Spot]] {
        struct Key: Hashable { let part: String; let x, y, z: Int }
        struct Place { let key: Key; var area = 0.0, best = 0.0, at = P(), out = P(), rate: Double? }
        let cells = sizes.map { shapes -> [Place] in
            var all: [Place] = [], index: [Key: Int] = [:]
            for shape in shapes {
                for i in 0..<shape.corners.count / 3 {
                    let (a, b, c) = shape.triangle(i), n = cross(b - a, c - a), area = length(n) / 2
                    guard area > 0 else { continue }
                    let middle = (a + b + c) / 3
                    let key = Key(part: shape.part, x: Int((middle.x / cell).rounded(.down)), y: Int((middle.y / cell).rounded(.down)), z: Int((middle.z / cell).rounded(.down)))
                    let place = index[key] ?? all.count
                    if place == all.count { all.append(Place(key: key)); index[key] = place }
                    all[place].area += area
                    let rate = (shape.rates.indices.contains(i) ? shape.rates[i] : nil).flatMap { abs($0) >= least ? $0 : nil }
                    let good = rate == nil ? area : 1000 * area  // sooner one that can be pulled
                    // a real point of the surface, not a middle beside it
                    if good > all[place].best { (all[place].best, all[place].at, all[place].out, all[place].rate) = (good, middle, n / (2 * area), rate) }
                }
            }
            return all
        }
        var shared: [Key: Int] = [:]
        for place in cells.joined() { shared[place.key, default: 0] += 1 }
        return cells.map { all in
            Set(all.map { shared[$0.key]! }).sorted().prefix(4).flatMap { n in
                some(all.filter { shared[$0.key] == n }.map { ($0.area, Spot(part: $0.key.part, at: $0.at, out: $0.out, rate: $0.rate)) })
            }
        }
    }

    // the one nearest their middle, then each time the one farthest from those taken, to have some on every side
    private static func some(_ all: [(area: Double, spot: Spot)]) -> [Spot] {
        let pulls = all.filter { $0.spot.rate != nil }, own = pulls.isEmpty ? all : pulls
        let area = own.reduce(0) { $0 + $1.area }, middle = own.reduce(P()) { $0 + $1.spot.at * $1.area } / area
        guard var next = own.indices.min(by: { length(own[$0].spot.at - middle) < length(own[$1].spot.at - middle) }) else { return [] }
        var taken: [Spot] = [], far = own.map { _ in Double.infinity }
        while taken.count < min(14, own.count) {
            taken.append(own[next].spot)
            for i in own.indices { far[i] = min(far[i], length(own[i].spot.at - own[next].spot.at)) }
            next = far.indices.reduce(0) { far[$1] > far[$0] ? $1 : $0 }
        }
        return taken
    }

    // MARK: - the whole size

    public struct Span: Sendable, Equatable {
        // a place to draw it from: a corner of the surface, the way that leads off the shape there, and how many mm further
        // the shape goes that way, for a line past all of it
        public struct Foot: Sendable, Equatable { public let at, side: P; public let clear: Double }
        public let out: P
        public let both: Bool  // the two ends move
        public let long: Double
        public let feet: [Foot]
    }

    // The length a size stands for, through one of its places: a width from one side to the other, a radius from the middle to
    // the round surface, a height from where it starts. nil when the surface doesn't go out as far as the size grows, or half of
    // that on both sides, as with an angle or a number of teeth. value: the size when the shapes were made
    public static func span(_ shapes: [Shape], _ spot: Spot, value: Double) -> Span? {
        guard let rate = spot.rate, value > 0 else { return nil }
        let (at, out) = (spot.at, spot.out), both = abs(abs(rate) - 0.5) < 0.012
        guard both || abs(abs(rate) - 1) < 0.024 else { return nil }
        // two ways across it, one of them level
        var u = unit(cross(abs(out.z) > 0.9 ? P(0, 1, 0) : P(0, 0, 1), out)), v = cross(out, u)
        let depth = dot(at, out), other = depth - (rate < 0 ? -1 : 1) * value, near = 0.1 + 0.012 * value
        var surface: [(n: P, corners: [P])] = [], bends: [P] = [], corners: [P] = [], opposite = false
        for shape in shapes where shape.part == spot.part {
            for i in 0..<shape.corners.count / 3 {
                let (a, b, c) = shape.triangle(i)
                corners.append(a)
                guard shape.rates.indices.contains(i), let has = shape.rates[i], abs(has - rate) < 0.03 else { continue }
                let n = unit(cross(b - a, c - a)), faces = dot(n, out), deep = (dot(a, out) + dot(b, out) + dot(c, out)) / 3
                if faces > 0.99, abs(deep - depth) < near {
                    surface.append((n, [a, b, c]))
                } else if faces < -0.98, abs(deep - other) < near + 0.02 * value {
                    opposite = true
                } else if faces > 0.7, faces < 0.95, abs(deep - depth) < value {
                    bends.append(unit(n - out * faces))
                }
            }
        }
        if both, !opposite { return nil }
        var feet: [Span.Foot] = []
        func past(_ at: P, _ side: P) -> Double { corners.reduce(-.infinity) { max($0, dot($1, side)) } - dot(at, side) }
        // beside the surface, and past the shape where it goes further
        func add(_ at: P, _ side: P) {
            feet.append(.init(at: at, side: side, clear: 0))
            let clear = past(at, side)
            if clear > 0.5, clear < 1.5 * value { feet.append(.init(at: at, side: side, clear: clear)) }
        }
        if let bend = bends.first {
            // round: through its middle, at one end of it. A ball has no ends
            if bends.allSatisfy({ abs(dot($0, bend)) > 0.99 }) {
                (u, v) = (bend, unit(cross(out, bend)))
                let flat = surface.filter { dot($0.n, out) > 0.9999 }.flatMap(\.corners).filter { abs(dot($0, u) - dot(at, u)) < 0.3 * value }
                let us = flat.map { dot($0, u) }, vs = flat.map { dot($0, v) }
                if let low = us.min(), let high = us.max(), let first = vs.min(), let last = vs.max() {
                    for (end, side) in [(first, -1.0), (last, 1.0)] {
                        let at = out * depth + u * ((low + high) / 2) + v * end
                        add(at, v * side)
                        // a thick round is in the way of its own middle: in front of it, and behind
                        if both, rate > 0 { for way in [u, -u] { feet.append(.init(at: at, side: way, clear: max(value / 2, past(at, way)))) } }
                    }
                }
            }
        } else {
            // flat: at its corners
            for (x, y) in [(1.0, 1.0), (1, -1), (-1, 1), (-1, -1)] {
                let side = unit(u * x + v * y)
                var best: P?, most = -Double.infinity
                for corner in surface.lazy.flatMap(\.corners) where dot(corner, side) > most { (best, most) = (corner, dot(corner, side)) }
                if let best { add(best, side) }
            }
        }
        return Span(out: out, both: both, long: value, feet: feet.isEmpty ? [.init(at: at, side: P(), clear: 0)] : feet)
    }

    // how far down each name goes so that none covers another, as near to where they want to be as they can, in order
    public static func spread(_ wanted: [Double], height: Double, top: Double, bottom: Double) -> [Double] {
        var out: [Double] = []
        for y in wanted { out.append(max(y, top, out.last.map { $0 + height } ?? top)) }
        var most = bottom
        for i in out.indices.reversed() { out[i] = min(out[i], most); most -= height }
        return out.map { max($0, top) }
    }

    private static func dot(_ a: P, _ b: P) -> Double { SurfaceChanges.dot(a, b) }
    private static func cross(_ a: P, _ b: P) -> P { SurfaceChanges.cross(a, b) }
    private static func length(_ a: P) -> Double { SurfaceChanges.length(a) }
    private static func unit(_ a: P) -> P { let long = length(a); return long > 0 ? a / long : a }
}
