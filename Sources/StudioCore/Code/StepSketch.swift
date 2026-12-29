import Foundation

// The 2D sketch of a step that is flat, such as `Circle(d: 5)` or the `.fillet(2)` after a `Rectangle`, with its sizes. In the
// program that steps back, see StepBack, each has a call after it, `.code2cadDrawn("Cup.swift 3")`, which prints the edges of
// the one asked for. That gives every outline, also after its corners are rounded or with holes cut in it
public enum StepSketch {
    // its place among the flat steps of its file, from 0. The code can change its numbers meanwhile, not what shapes it has
    public struct Place: Codable, Sendable, Equatable {
        public let file: String
        public let n, count: Int
    }

    static let mark = "code2cadDrawn"
    public static let asking = "CODE2CAD_SKETCH"
    public static let answer = "DRAWN\t"
    public static let most = 24  // one in a loop can be another each time: this many are enough to look at

    public static func asked(_ place: Place) -> String { "\(place.file) \(place.n)" }

    // where the flat steps of each file end, UTF-16, in their order
    static func ends(_ texts: [String: String]) -> [String: [Int]] {
        Dictionary(grouping: CodeSteps.sketches(texts), by: \.file).mapValues { Set($0.map(\.to)).sorted() }
    }

    // the steps of the list, with how each flat one is asked for
    public static func placed(_ parts: [CodeSteps.Part], in texts: [String: String]) -> [CodeSteps.Part] {
        let ends = ends(StepOff.uncovered(texts))
        func placed(_ steps: [CodeSteps.Step]) -> [CodeSteps.Step] {
            steps.map { step in
                var step = step
                if step.isSketch, let all = ends[step.file], let n = all.firstIndex(of: step.to) { step.sketch = Place(file: step.file, n: n, count: all.count) }
                step.steps = placed(step.steps)
                return step
            }
        }
        return parts.map { part in
            var part = part
            part.steps = placed(part.steps)
            return part
        }
    }

    // still the same shapes, only other numbers perhaps
    public static func has(_ place: Place, in texts: [String: String]) -> Bool {
        ends(texts)[place.file].map { $0.count == place.count && $0.indices.contains(place.n) } ?? false
    }

    // the code with a call after each of them
    public static func marked(_ texts: [String: String]) -> [String: String] {
        var out = texts
        for (file, ends) in ends(texts) {
            guard let text = texts[file], text.contains(letCADImport) else { continue }
            var made = "", at = 0
            for (n, end) in ends.enumerated() {
                made += text.slice(utf16: at, end) + ".\(mark)(\"\(file) \(n)\")"
                at = end
            }
            out[file] = made + text.slice(utf16: at, text.utf16.count)
        }
        return out
    }

    // MARK: - what the program says

    // a line, an arc or a curve, as the page draws the sides of an `Outline { rules }`
    public struct Side: Encodable, Sendable, Equatable {
        public let name, kind: String
        public let start: [Double]
        public let heading, length, curvature: Double  // radians, and to the left above 0
        public let points: [[Double]]?  // of a curve that is no arc
        public let loop: Int  // the closed line it is in: an outside, or a hole
    }

    typealias Point = SIMD2<Double>

    private struct Piece {
        var points: [Point]
        var arc: (middle: Point, radius: Double, turn: Double)?  // turn: radians, to the left above 0
        var isLine: Bool { points.count == 2 }
    }

    // one line of the program's answer; nil for another line
    public static func sides(_ line: String) -> [Side]? {
        guard line.hasPrefix(answer) else { return nil }
        let loops = line.dropFirst(answer.count).split(separator: "|").map { loop in
            loop.split(separator: ";").map { edge in
                edge.split(separator: " ").compactMap { point -> Point? in
                    let n = point.split(separator: ",").compactMap { Double($0) }
                    return n.count == 2 && n.allSatisfy(\.isFinite) ? Point(n[0], n[1]) : nil
                }
            }.filter { $0.count > 1 }
        }
        var sides: [Side] = []
        for (loop, edges) in loops.filter({ !$0.isEmpty }).enumerated() {
            for piece in joined(ordered(edges).map(piece)) { sides.append(side(piece, "\(sides.count + 1)", loop)) }
        }
        return sides
    }

    private static func long(_ v: Point) -> Double { (v * v).sum().squareRoot() }
    private static func cross(_ a: Point, _ b: Point) -> Double { a.x * b.y - a.y * b.x }

    // each from where the one before it ends, all counterclockwise
    private static func ordered(_ edges: [[Point]]) -> [[Point]] {
        var out = edges
        if out.count > 1 {
            let a = out[0], b = out[1]
            func gap(_ p: Point) -> Double { min(long(p - b.first!), long(p - b.last!)) }
            if gap(a.first!) < gap(a.last!) { out[0].reverse() }
            for i in 1..<out.count where long(out[i - 1].last! - out[i].first!) > long(out[i - 1].last! - out[i].last!) { out[i].reverse() }
        }
        let all = out.flatMap { $0 }, area = all.indices.reduce(0.0) { $0 + cross(all[$1], all[($1 + 1) % all.count]) }
        return area < 0 ? out.reversed().map { $0.reversed() } : out
    }

    private static func piece(_ points: [Point]) -> Piece {
        guard points.count > 2 else { return Piece(points: points) }
        // the circle through three of them, when all the others are on it
        let isClosed = long(points.first! - points.last!) < 1e-6, n = points.count - 1
        let (a, b, c) = (points[0], points[isClosed ? n / 3 : n / 2], points[isClosed ? 2 * n / 3 : n])
        let (u, v) = (b - a, c - a), d = 2 * cross(u, v)
        if abs(d) < 1e-9 * long(u) * long(v) {
            let along = points.last! - points[0]
            return points.allSatisfy { abs(cross(along, $0 - points[0])) < 1e-6 * long(along) } ? Piece(points: [points[0], points.last!]) : Piece(points: points)
        }
        let (uu, vv) = ((u * u).sum(), (v * v).sum())
        let middle = a + Point(v.y * uu - u.y * vv, u.x * vv - v.x * uu) / d, radius = long(a - middle)
        guard points.allSatisfy({ abs(long($0 - middle) - radius) < 1e-4 * max(1, radius) }) else { return Piece(points: points) }
        let turn = zip(points, points.dropFirst()).reduce(0.0) { sum, next in
            let (p, q) = (next.0 - middle, next.1 - middle)
            return sum + atan2(cross(p, q), (p * q).sum())
        }
        return Piece(points: points, arc: (middle, radius, turn))
    }

    // what goes on in the same line or circle is one side: the kernel makes a circle of two halves
    private static func joined(_ pieces: [Piece]) -> [Piece] {
        func together(_ a: Piece, _ b: Piece) -> Piece? {
            if let p = a.arc, let q = b.arc {
                guard long(p.middle - q.middle) < 1e-4, abs(p.radius - q.radius) < 1e-4, p.turn * q.turn > 0 else { return nil }
                return Piece(points: a.points + b.points.dropFirst(), arc: (p.middle, p.radius, p.turn + q.turn))
            }
            guard a.isLine, b.isLine else { return nil }
            let (u, v) = (a.points[1] - a.points[0], b.points[1] - b.points[0])
            return abs(cross(u, v)) < 1e-7 * long(u) * long(v) && (u * v).sum() > 0 ? Piece(points: [a.points[0], b.points[1]]) : nil
        }
        var out: [Piece] = []
        for piece in pieces {
            if let last = out.last, let both = together(last, piece) { out[out.count - 1] = both } else { out.append(piece) }
        }
        if out.count > 1, let both = together(out.last!, out[0]) {
            out[0] = both
            out.removeLast()
        }
        return out
    }

    private static func side(_ piece: Piece, _ number: String, _ loop: Int) -> Side {
        let points = piece.points, start = points[0], along = points.last! - start
        if let arc = piece.arc {
            let out = start - arc.middle, isWhole = abs(arc.turn) > 2 * .pi - 1e-6
            return Side(name: "\(isWhole ? "circle" : "arc") \(number)", kind: isWhole ? "circle" : "arc", start: [start.x, start.y],
                        heading: atan2(out.y, out.x) + (arc.turn > 0 ? .pi / 2 : -.pi / 2), length: arc.radius * abs(arc.turn),
                        curvature: (arc.turn > 0 ? 1 : -1) / arc.radius, points: nil, loop: loop)
        }
        return Side(name: "\(piece.isLine ? "line" : "curve") \(number)", kind: piece.isLine ? "line" : "curve", start: [start.x, start.y], heading: atan2(along.y, along.x),
                    length: zip(points, points.dropFirst()).reduce(0) { $0 + long($1.1 - $1.0) }, curvature: 0,
                    points: piece.isLine ? nil : points.map { [$0.x, $0.y] }, loop: loop)
    }
}
