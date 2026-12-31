import Foundation

// The shapes of a sketch drawn on a face: a rectangle and a circle by their middle and size, and a path of lines and arcs that
// closes. The browser page has the same in sketch-shapes.js
public enum SketchShape: Sendable, Equatable {
    public typealias Q = SIMD2<Double>
    case rectangle(Q, size: Q), circle(Q, width: Double)
    // bulges: of the side after each point, 0 for a line, and for an arc the tangent of a quarter of the angle it goes round, more
    // than 0 to the left (counterclockwise), so it stays the same shape when its ends move
    case outline([Q], bulges: [Double])

    public static func rectangle(from a: Q, to b: Q) -> SketchShape { .rectangle(tidy((a + b) / 2), size: tidy(pointwiseMax(a - b, b - a))) }

    static func tidy(_ value: Double) -> Double { (value * 1000).rounded() / 1000 + 0 }  // no -0
    static func tidy(_ p: Q) -> Q { Q(tidy(p.x), tidy(p.y)) }
    static func cross(_ a: Q, _ b: Q) -> Double { a.x * b.y - a.y * b.x }
    static func dot(_ a: Q, _ b: Q) -> Double { (a * b).sum() }
    public static func far(_ a: Q, _ b: Q) -> Double { hypot(a.x - b.x, a.y - b.y) }

    // MARK: - arcs

    // a side between two points
    public struct Side: Sendable {
        public let a, b: Q, bulge: Double
        public init(_ a: Q, _ b: Q, _ bulge: Double) { (self.a, self.b, self.bulge) = (a, b, bulge) }

        // of the arc through m, straight when they are in line
        init(_ a: Q, through m: Q, _ b: Q) {
            let p = a - m, q = b - m, turn = cross(p, q)
            self.init(a, b, abs(turn) < 1e-9 ? 0 : (turn < 0 ? 1 : -1) * tan((.pi - atan2(abs(turn), dot(p, q))) / 2))
        }
        // of the arc that leaves a in that direction
        init(_ a: Q, along way: Q, _ b: Q) {
            let angle = atan2(cross(way, b - a), dot(way, b - a))
            self.init(a, b, abs(angle) > .pi - 0.01 ? 0 : tan(angle / 2))
        }

        public var length: Double { far(a, b) }  // from end to end
        public var middle: Q { (a + b) / 2 }
        // the point halfway along it
        public var through: Q { let d = b - a; return middle + Q(d.y, -d.x) * bulge / 2 }
        public var radius: Double { length * (1 + bulge * bulge) / (4 * abs(bulge)) }

        // on the same side and as much of the circle, or half a circle when that is too small to reach
        func with(radius: Double) -> Side {
            let angle = asin(min(1, length / 2 / radius)) / 2  // a quarter of what it goes round
            return Side(a, b, (bulge < 0 ? -1 : 1) * tan(abs(bulge) > 1 ? .pi / 2 - angle : angle))
        }
        // which way it goes at its end, or at its start
        func heading(atStart: Bool = false) -> Q {
            let d = b - a, turn = 2 * atan(bulge) * (atStart ? -1 : 1), long = length > 0 ? length : 1
            return Q(d.x * cos(turn) - d.y * sin(turn), d.x * sin(turn) + d.y * cos(turn)) / long
        }
        // without its last
        public var points: [Q] {
            guard bulge != 0, length > 0 else { return [a] }
            let m = through, way = m - middle, center = m - way / far(m, middle) * radius, turn = 4 * atan(bulge), from = atan2(a.y - center.y, a.x - center.x)
            let count = max(2, Int((abs(turn) / (.pi / 24)).rounded(.up)))
            return (0..<count).map { i in
                let angle = from + turn * Double(i) / Double(count)
                return i == 0 ? a : center + Q(cos(angle), sin(angle)) * radius
            }
        }
    }

    // MARK: - round it

    public var sides: [Side] {
        guard case .outline(let points, let bulges) = self else { return [] }
        return points.indices.map { Side(points[$0], points[($0 + 1) % points.count], bulges[$0]) }
    }

    public var points: [Q] {
        switch self {
        case .circle(let at, let width): (0..<72).map { at + Q(cos(Double($0) * .pi / 36), sin(Double($0) * .pi / 36)) * width / 2 }
        case .rectangle(let at, let size): [Q(-1, -1), Q(1, -1), Q(1, 1), Q(-1, 1)].map { at + size * $0 / 2 }
        case .outline: sides.flatMap(\.points)
        }
    }

    private static func area(_ points: [Q]) -> Double { points.indices.reduce(0) { $0 + cross(points[$1], points[($1 + 1) % points.count]) } / 2 }
    public var area: Double { Swift.abs(Self.area(points)) }

    static func inside(_ p: Q, _ points: [Q]) -> Bool {
        points.indices.reduce(false) { isIn, i in
            let a = points[i], b = points[(i + 1) % points.count]
            return (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x ? !isIn : isIn
        }
    }

    static func distance(_ p: Q, _ points: [Q]) -> Double {
        points.indices.map { i in
            let a = points[i], way = points[(i + 1) % points.count] - a, long = dot(way, way)
            return far(p, a + way * (long > 0 ? max(0, min(1, dot(p - a, way) / long)) : 0))
        }.min() ?? .infinity
    }

    // whether two pieces of line cross or touch
    private static func meet(_ a: Q, _ b: Q, _ c: Q, _ d: Q) -> Bool {
        func side(_ p: Q, _ q: Q, _ r: Q) -> Int { let v = cross(q - p, r - p); return abs(v) < 1e-9 ? 0 : v > 0 ? 1 : -1 }
        func on(_ p: Q, _ q: Q, _ r: Q) -> Bool { side(p, q, r) == 0 && dot(r - p, r - q) <= 1e-12 }
        return side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0 || on(a, b, c) || on(a, b, d) || on(c, d, a) || on(c, d, b)
    }

    // what is wrong with it
    public var problem: String? {
        let points = points, n = points.count
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return "That has no size" }
        if case .outline = self {
            for i in 0..<n {
                for j in i + 2..<max(n, i + 2) where (j + 1) % n != i && Self.meet(points[i], points[i + 1], points[j], points[(j + 1) % n]) { return "Its sides cross each other" }
            }
        }
        return area < 0.01 ? "That has no size" : nil
    }

    // one that is all inside another is a hole in it, and one inside the hole stands by itself again
    public static func nested(_ shapes: [SketchShape]) -> [(shape: SketchShape, holes: [SketchShape])] {
        let all = shapes.map { (points: $0.points, area: $0.area) }
        func apart(_ p: [Q], _ q: [Q]) -> Bool { !p.indices.contains { i in q.indices.contains { meet(p[i], p[(i + 1) % p.count], q[$0], q[($0 + 1) % q.count]) } } }
        let around = all.indices.map { i in all.indices.filter { $0 != i && all[$0].area > all[i].area && inside(all[i].points[0], all[$0].points) && apart(all[i].points, all[$0].points) } }
        return all.indices.filter { around[$0].count % 2 == 0 }.map { i in
            (shapes[i], all.indices.filter { around[$0].count % 2 == 1 && around[$0].min { all[$0].area < all[$1].area } == i }.map { shapes[$0] })
        }
    }

    // MARK: - its dimensions

    // drawn beside `at`, on the side that is not `away`
    public struct Dimension: Sendable, Equatable {
        public enum Key: Hashable, Sendable { case width, height, side(Int), length, angle, radius }
        public let key: Key, name: String
        public var sign = "", unit = ""
        public let value: Double, at, away: Q
    }

    public var dimensions: [Dimension] {
        switch self {
        case .circle(let at, let width): return [Dimension(key: .width, name: "Diameter", sign: "Ø", value: width, at: at - Q(0, width / 2), away: at)]
        case .rectangle(let at, let size):
            return [Dimension(key: .width, name: "Width", value: size.x, at: at - Q(0, size.y / 2), away: at),
                    Dimension(key: .height, name: "Height", value: size.y, at: at + Q(size.x / 2, 0), away: at)]
        case .outline:
            let all = points
            return sides.enumerated().map { i, side in
                if side.bulge != 0 { return Dimension(key: .side(i), name: "Radius", sign: "R", value: side.radius, at: side.through, away: side.middle) }
                // on the outer side of the line
                let d = side.b - side.a, one = side.middle + Q(-d.y, d.x) / 100
                return Dimension(key: .side(i), name: "Length", value: side.length, at: side.middle, away: Self.inside(one, all) ? one : side.middle * 2 - one)
            }
        }
    }

    // The shape with one of them changed. A line gets longer at its end and takes the sides after it along, until one that goes
    // back the same way makes up for it: so an L stays an L
    public func resized(_ key: Dimension.Key, _ value: Double) -> SketchShape {
        switch (self, key) {
        case (.circle(let at, _), .width): return .circle(at, width: value)
        case (.rectangle(let at, let size), .width): return .rectangle(at, size: Q(value, size.y))
        case (.rectangle(let at, let size), .height): return .rectangle(at, size: Q(size.x, value))
        case (.outline(var points, var bulges), .side(let n)) where points.indices.contains(n):
            let side = sides[n], count = points.count
            guard side.bulge == 0 else {
                bulges[n] = side.with(radius: value).bulge
                return .outline(points, bulges: bulges)
            }
            let way = (side.b - side.a) / side.length, by = way * (value - side.length)
            var moved: [Int] = [], ends = false
            for i in (1..<count).map({ (n + $0) % count }) {
                moved.append(i)
                let next = points[(i + 1) % count] - points[i]
                if bulges[i] == 0, abs(Self.cross(way, next)) < 1e-6 * Self.far(next, Q()), Self.dot(next, next - by) > 0 { ends = true; break }
            }
            for i in ends ? moved : Array(moved.prefix(1)) { points[i] = Self.tidy(points[i] + by) }
            return .outline(points, bulges: bulges)
        default: return self
        }
    }

    // where it is: its middle, or where an outline starts
    public var place: Q {
        switch self {
        case .circle(let at, _), .rectangle(let at, _): at
        case .outline(let points, _): points[0]
        }
    }

    public func moved(_ by: Q) -> SketchShape {
        switch self {
        case .circle(let at, let width): .circle(Self.tidy(at + by), width: width)
        case .rectangle(let at, let size): .rectangle(Self.tidy(at + by), size: size)
        case .outline(let points, let bulges): .outline(points.map { Self.tidy($0 + by) }, bulges: bulges)
        }
    }

    // what can be dragged: the corners, and the side of a circle
    public var handles: [Q] {
        switch self {
        case .circle(let at, let width): [at + Q(width / 2, 0)]
        case .rectangle: points
        case .outline(let points, _): points
        }
    }

    public func dragged(_ handle: Int, to: Q) -> SketchShape {
        switch self {
        case .circle(let at, _): return .circle(at, width: Self.tidy(2 * Self.far(at, to)))
        case .rectangle: return .rectangle(from: points[(handle + 2) % 4], to: to)
        case .outline(var points, let bulges):
            points[handle] = Self.tidy(to)
            return .outline(points, bulges: bulges)
        }
    }

    // MARK: - as the server takes it

    public func written(holes: [SketchShape] = []) -> SketchEdit.Shape {
        let inner = holes.isEmpty ? nil : holes.map { $0.written() }
        switch self {
        case .circle(let at, let width): return .init(.circle, x: at.x, y: at.y, width: width, holes: inner)
        case .rectangle(let at, let size): return .init(.rectangle, x: at.x, y: at.y, width: size.x, height: size.y, holes: inner)
        case .outline(let points, _):
            func list(_ p: Q) -> [Double] { [p.x, p.y] }
            return .init(.outline, x: points[0].x, y: points[0].y, segments: sides.map { .init(to: list($0.b), through: $0.bulge == 0 ? nil : list(Self.tidy($0.through))) }, holes: inner)
        }
    }
}
