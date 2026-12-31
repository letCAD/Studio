import Foundation

// A part to measure on: its edges and faces where the parts are put together, what a click takes of them, and what is said of that.
// The browser page has the same in measure.js
public final class MeasuredPart {
    public typealias P = SIMD3<Double>

    public enum Place: Hashable { case corner(line: Int, end: Int), edge(Int), face(Int), free(P) }  // end: 0, 1 for the middle, 2; face: its first triangle
    public struct Taken: Equatable {
        public let part: String, place: Place, shape: MeasureShape
        public static func == (a: Self, b: Self) -> Bool { a.part == b.part && a.place == b.place }
    }

    public let name: String
    public let moved: P  // from its mesh to where it is put together
    public let lines: [MeasureShape]
    private let faces: PartFaces
    private var found: [Int: MeasureShape] = [:]

    // lines: sharp and smooth, x, y, z of each point along one
    public init(_ name: String, _ faces: PartFaces, lines: [[Float]], moved: P = P()) {
        (self.name, self.faces, self.moved) = (name, faces, moved)
        self.lines = lines.map { line in .edge(stride(from: 0, to: line.count - 2, by: 3).map { P(Double(line[$0]), Double(line[$0 + 1]), Double(line[$0 + 2])) + moved }) }
    }

    public func triangles(_ face: Int) -> [Int] { faces.face(face).triangles }

    // MARK: - what is taken

    public func corner(_ n: Int, _ end: Int) -> Taken {
        let points = lines[n].points
        return Taken(part: name, place: .corner(line: n, end: end), shape: .point(end == 1 ? lines[n].middle : end == 0 ? points[0] : points[points.count - 1]))
    }
    public func edge(_ n: Int) -> Taken { Taken(part: name, place: .edge(n), shape: lines[n]) }
    public func face(_ triangle: Int) -> Taken {
        let triangles = faces.face(triangle).triangles, first = triangles.first ?? triangle
        let shape = found[first] ?? .face(triangles.flatMap { f in (0..<3).map { faces.corners[3 * f + $0] + moved } }, lines: lines)
        found[first] = shape
        return Taken(part: name, place: .face(first), shape: shape)
    }
    public func free(_ at: P) -> Taken { Taken(part: name, place: .free(at), shape: .point(at + moved)) }  // at: of its mesh

    // the same corner, edge or face of the part as it is now: its edges keep their order while only sizes change
    public func again(_ old: Taken, was: MeasuredPart) -> Taken? {
        guard lines.map(\.kind) == was.lines.map(\.kind) else { return nil }
        switch old.place {
        case .corner(let n, let end): return corner(n, end)
        case .edge(let n): return edge(n)
        case .free: return nil
        case .face:  // known by the edges round it
            guard let first = old.shape.rim.first else { return nil }
            let ends = lines[first].raw.prefix(2).map { $0 - moved }
            for f in 0..<faces.corners.count / 3 where ends.allSatisfy({ end in (0..<3).contains { SurfaceChanges.length(faces.corners[3 * f + $0] - end) < 1e-3 } }) {
                let next = face(f)
                if next.shape.kind == old.shape.kind, next.shape.rim == old.shape.rim { return next }
            }
            return nil
        }
    }

    // under the pointer: a corner or the middle of a straight edge, else an edge. shown: parts and how far each is drawn from where it
    // is put together; screen: x and y in the view, and how far from the eye, not above 0 behind it; sees: nothing is in front of it
    public static func pick(_ at: CGPoint, _ shown: [(part: MeasuredPart, by: P)], screen: (P) -> P, sees: (P) -> Bool) -> Taken? {
        var corners: [(away: Double, at: P, take: () -> Taken)] = [], edges = corners
        let x = Double(at.x), y = Double(at.y)
        for (part, by) in shown {
            for (n, line) in part.lines.enumerated() {
                let flat = line.points.map { screen($0 + by) }
                var best = 7.0, near: P?, long = 0.0
                for i in 1..<max(flat.count, 1) {
                    let a = flat[i - 1], b = flat[i], dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy
                    if a.z <= 0 || b.z <= 0 { continue }
                    let t = l > 0 ? min(max(((x - a.x) * dx + (y - a.y) * dy) / l, 0), 1) : 0, away = hypot(a.x + t * dx - x, a.y + t * dy - y)
                    long += l.squareRoot()
                    if away < best { (best, near) = (away, line.points[i - 1] + (line.points[i] - line.points[i - 1]) * (t / b.z / ((1 - t) / a.z + t / b.z)) + by) }
                }
                if let near { edges.append((best, near, { part.edge(n) })) }
                if line.whole { continue }
                // a short edge keeps room for itself between its ends
                for end in line.kind == .line ? [0, 1, 2] : [0, 2] {
                    let p = part.corner(n, end).shape.points[0] + by, v = screen(p), away = hypot(v.x - x, v.y - y)
                    if v.z > 0, away < min(end == 1 ? 7 : 10, long / 5) { corners.append((end == 1 ? away + 10 : away, p, { part.corner(n, end) })) }
                }
            }
        }
        for list in [corners, edges] {
            if let first = list.sorted(by: { $0.away < $1.away }).prefix(4).first(where: { sees($0.at) }) { return first.take() }
        }
        return nil
    }
}

// What is said of one or two of them, and what is drawn: a number on a line between two places, or at one
public struct Measured {
    public typealias P = SIMD3<Double>
    public struct End { public let part: String, at: P }
    public struct Row: Equatable { public let name, value: String }

    public private(set) var what = "", text = "", rows: [Row] = [], ends: [End] = []
    public private(set) var beyond: [End?] = []  // for each end beside its face or edge: the nearest place on that
    public private(set) var dots = false

    public init(_ one: MeasuredPart.Taken) {
        let s = one.shape
        (ends, dots) = ([End(part: one.part, at: s.middle)], s.kind == .point)
        let size = "\(Self.mm(s.length, s.rough)) mm", area = Row(name: "Area", value: "\(Self.mm(s.area, s.roughArea)) mm²")
        let round = s.sweep >= .pi + 0.01, across = round ? "Ø \(Self.mm(2 * s.radius)) mm" : "R \(Self.mm(s.radius)) mm"
        switch s.kind {
        case .point: (what, text) = ("Point", (0..<3).map { Self.mm(s.points[0][$0]) }.joined(separator: ", "))
        case .line: (what, text, rows) = ("Length", size, Self.steps(s.points[0], s.points[1]))
        case .circle: (what, text, rows) = (round ? "Diameter" : "Radius", across, (round ? [] : [Row(name: "Angle", value: Self.angle(s.sweep * 180 / .pi))]) + [Row(name: "Length", value: size)])
        case .curve: (what, text) = ("Length", size)
        case .flat, .face: (what, text) = ("Area", area.value)
        case .cylinder: (what, text, rows) = (round ? "Diameter" : "Radius", across, [Row(name: "Height", value: "\(Self.mm(s.height)) mm"), area])
        case .sphere: (what, text, rows) = ("Diameter", across, [area])
        }
        rows.append(Row(name: "", value: "Click another to measure to it"))
    }

    public init(_ one: MeasuredPart.Taken, _ other: MeasuredPart.Taken) {
        let m = one.shape.between(other.shape)
        switch m.says {
        case .distance: what = "Distance"
        case .centres: what = "Between centres"
        case .centre: what = "From the centre"
        case .nearest: what = "Nearest"
        case .angle: what = "Angle"
        case .touching: what = ""
        }
        text = m.says == .angle ? Self.angle(m.value) : m.says == .touching ? "Touching" : "\(Self.mm(m.value, m.rough)) mm"
        ends = [End(part: one.part, at: m.a), End(part: other.part, at: m.b)]
        if let near = m.near { rows.append(Row(name: "Nearest", value: "\(Self.mm(near.far, near.rough)) mm")) }
        if m.says == .angle {
            if m.value < 89.95 { rows.append(Row(name: "or", value: Self.angle(180 - m.value))) }
            ends.removeLast()
            return
        }
        if let angle = m.angle { rows.append(Row(name: "Angle", value: Self.angle(angle))) }
        if m.same { rows.append(Row(name: "", value: "Same centre")) }
        rows += Self.steps(m.a, m.b)
        dots = true
        beyond = zip([one, other], ends).map { taken, end in
            guard taken.shape.kind == .line || taken.shape.kind == .flat else { return nil }
            let to = taken.shape.between(.point(end.at))
            return (to.near?.a ?? (to.says == .nearest ? to.a : nil)).map { End(part: taken.part, at: $0) }
        }
    }

    // two decimals, or three where the shape has them; rough: where it is measured on triangles
    static func mm(_ value: Double, _ rough: Bool = false) -> String {
        let short = (value * 100).rounded() / 100
        return (rough ? "≈ " : "") + numberText(rough || abs(short - value) < 7e-4 ? short : (value * 1000).rounded() / 1000)
    }
    static func angle(_ value: Double) -> String { numberText(abs(value - value.rounded()) < 0.02 ? value.rounded() : (value * 100).rounded() / 100) + "°" }

    // along each axis, when it goes along more than one
    private static func steps(_ a: P, _ b: P) -> [Row] {
        let by = (0..<3).map { abs(a[$0] - b[$0]) }
        return by.filter { $0 > 1e-3 }.count > 1 ? zip(["X", "Y", "Z"], by).map { Row(name: $0, value: "\(mm($1)) mm") } : []
    }
}
