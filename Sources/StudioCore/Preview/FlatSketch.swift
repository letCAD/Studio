import Foundation

// A 2D sketch of the model as it is shown flat: `Outline { rules }`, as LetCAD's DrawnSketch describes it with the instant preview,
// or a step without rules, whose sides StepSketch gives. The browser page has the same in flat-sketch.js
public struct FlatSketch: Decodable, Sendable, Equatable {
    public typealias Q = SIMD2<Double>

    public struct Side: Decodable, Sendable, Equatable {
        public let name, kind: String
        let start: [Double]
        public let heading, length, curvature: Double  // radians, and to the left above 0
        var points: [[Double]]?  // of a curve that is no arc
        var loop: Int?
        var free: [String]?  // what no rule decides: "start", "direction", "length", "radius"
        public var file: String?, line, column: Int?

        public var isStraight: Bool { points == nil && abs(curvature * length) < 1e-6 }
        public var isCircle: Bool { kind == "circle" }
        public var isCurve: Bool { points != nil }
        var from: Q { Q(start[0], start[1]) }
        public var open: [String] { (free ?? []).filter { $0 != "start" } }  // one that only moves along isn't free itself
        public var radius: Double { 1 / abs(curvature) }
        public var size: Double { isStraight || isCurve ? length : radius }
        public var sizeText: String { isStraight || isCurve ? digits(length) : isCircle ? "⌀" + digits(2 * radius) : "R" + digits(radius) }

        // where it is after that much of its length
        func at(_ along: Double) -> Q {
            let half = curvature * along / 2, chord = abs(half) < 1e-9 ? along : along * sin(half) / half
            return from + Q(cos(heading + half), sin(heading + half)) * chord
        }
        // from its start to its end, a straight one only those two
        public var line2D: [Q] {
            if let points { return points.map { Q($0[0], $0[1]) } }
            let steps = isStraight ? 1 : min(max(Int((abs(curvature * length) / (.pi / 36)).rounded(.up)), 8), 400)
            return (0...steps).map { at(length * Double($0) / Double(steps)) }
        }
        public var place: OutlineRequest.Place? { file.flatMap { f in line.flatMap { l in column.map { .init(file: f, line: l, column: $0) } } } }
    }

    public struct Rule: Decodable, Sendable, Equatable {
        public enum State: String, Decodable, Sendable { case holds, twice, broken }
        public let label: String
        public let sides: [Int]
        public let state: State
        public var file: String?, line, column: Int?
        public var place: OutlineRequest.Place? { file.flatMap { f in line.flatMap { l in column.map { .init(file: f, line: l, column: $0) } } } }
    }

    public var sides: [Side]
    public var rules: [Rule] = []
    public var ways = 0  // how many more rules would decide all of it
    public var mirror: String?  // the axis the other half is across
    public var notes: [String] = []
    public var solved = true
    public private(set) var step: String?  // the step it is of, when it has no rules
    public var points: [OutlinePoint] = []  // and its points in the code
    private var says = ""

    private enum CodingKeys: CodingKey { case sides, rules, ways, mirror, notes, solved }

    // of a step: number n of several when it is another each time it is made
    public init(sides: [Side], points: [OutlinePoint] = [], of step: String, file: String, line: Int, isRuled: Bool, n: Int, count: Int, isMore: Bool) {
        self.sides = sides.map { var s = $0; (s.file, s.line) = (file, line); return s }
        (self.step, self.points, says) = (step, points, isRuled ? "" : "No rules")
        if !isRuled { notes.append(points.contains(where: \.isPlain) ? "It has no rules: its points are given in the code. Click one to change its numbers." : "It has no rules: its points and sizes are given in the code.") }
        if count > 1 {
            notes.append("It is made several times and isn't always the same. This is \(n > 0 ? "number \(n + 1)" : "the first") of \(count)\(isMore ? " or more" : ""), choose another above.")
        }
    }

    public var isPlain: Bool { step != nil }

    public static func digits(_ n: Double) -> String {
        let text = String(format: "%.2f", n).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return text == "-0" ? "0" : text.replacingOccurrences(of: "-", with: "−")
    }

    // MARK: - what it says

    public enum Kind: Sendable { case plain, broken, free, twice, decided }
    public var summary: (kind: Kind, text: String) {
        if isPlain { return (.plain, says) }
        if !solved { return (.broken, "Can’t be made") }
        if ways > 0 { return (.free, "Needs \(ways) more rule\(ways == 1 ? "" : "s")") }
        return rules.contains { $0.state == .twice } ? (.twice, "Has a rule too many") : (.decided, "Fully decided")
    }

    // what it is called among the others in the menu
    public static func label(_ i: Int, of all: [FlatSketch]) -> String {
        let s = all[i], first = s.sides.first
        let name = first?.file.map { "\($0.replacingOccurrences(of: ".swift", with: "")), line \(first?.line ?? 0)" } ?? "Sketch \(i + 1)"
        if let step = s.step { return "\(name): \(step)\(all.count > 1 ? " (\(i + 1) of \(all.count))" : "")" }
        let same = all.indices.filter { all[$0].isWritten(with: s) }
        return same.count > 1 && first != nil ? "\(name) (\(same.firstIndex(of: i)! + 1) of \(same.count))" : name
    }

    public func isWritten(with other: FlatSketch?) -> Bool { sides.first?.file == other?.sides.first?.file && sides.first?.line == other?.sides.first?.line }

    public func state(of i: Int) -> Kind {
        rules.contains { $0.sides.contains(i) && $0.state == .broken } ? .broken : sides[i].open.isEmpty ? .plain : .free
    }

    // MARK: - its lines

    func mirrored(_ line: [Q]) -> [Q] { line.map { mirror == "y" ? Q(-$0.x, $0.y) : Q($0.x, -$0.y) } }

    public var bounds: (low: Q, high: Q) {
        let own = sides.flatMap(\.line2D), all = mirror == nil ? own : own + mirrored(own), first = all.first ?? Q()
        return (all.reduce(first, pointwiseMin), all.reduce(first, pointwiseMax))
    }

    // the side drawn after this one; the last of a mirrored half ends on the axis
    func after(_ i: Int) -> Int? {
        guard isPlain else { return i + 1 < sides.count ? i + 1 : mirror == nil ? 0 : nil }
        return i + 1 < sides.count && sides[i + 1].loop == sides[i].loop ? i + 1 : sides.firstIndex { $0.loop == sides[i].loop }
    }

    // MARK: - the rules as symbols

    public struct Symbol: Sendable, Equatable {
        public enum Kind: Sendable { case horizontal, vertical, parallel, perpendicular, tangent, equal, fixed, fixedX, fixedY, angle }
        public let kind: Kind
        public let sides: [Int]  // in the order the rule names them
        var spot: String?  // the point that is fixed: start, end or center
        var degrees: Double?  // from +x for one side, how far the first turns from the second for two
    }

    // what a rule says, from LetCAD's label for it; nil for one without a symbol
    public func symbol(_ rule: Rule) -> Symbol? {
        let label = rule.label
        func name(_ i: Int) -> String { sides.indices.contains(i) ? sides[i].name : "?" }
        func rest(_ start: String) -> String? { label.hasPrefix(start) ? String(label.dropFirst(start.count)) : nil }
        if rule.sides.count == 1 {
            let i = rule.sides[0]
            guard sides.indices.contains(i) else { return nil }
            if label == "\(name(i)) horizontal" { return Symbol(kind: .horizontal, sides: [i]) }
            if label == "\(name(i)) vertical" { return Symbol(kind: .vertical, sides: [i]) }
            if sides[i].isStraight, let degrees = rest("\(name(i)) heading = ").flatMap(Double.init) {
                guard degrees.truncatingRemainder(dividingBy: 90) == 0 else { return Symbol(kind: .angle, sides: [i], degrees: degrees) }
                return Symbol(kind: degrees.truncatingRemainder(dividingBy: 180) == 0 ? .horizontal : .vertical, sides: [i])
            }
            for spot in ["start", "end", "center"] {
                for (way, kind) in [("", Symbol.Kind.fixed), (" x", .fixedX), (" y", .fixedY)] {
                    let point = "\(name(i)) \(spot)\(way)"
                    guard let other = rest("\(point) = ") ?? (label.hasSuffix(" = \(point)") ? String(label.dropLast(point.count + 3)) : nil) else { continue }
                    if other.range(of: way.isEmpty ? #"^\(-?[\d.]+, -?[\d.]+\)$"# : #"^-?[\d.]+$"#, options: .regularExpression) != nil { return Symbol(kind: kind, sides: [i], spot: spot) }
                }
            }
            return nil
        }
        guard rule.sides.count == 2 else { return nil }
        for (i, j) in [(rule.sides[0], rule.sides[1]), (rule.sides[1], rule.sides[0])] where sides.indices.contains(i) && sides.indices.contains(j) {
            let words: [(Symbol.Kind, String)] = [(.parallel, "parallel to \(name(j))"), (.perpendicular, "perpendicular to \(name(j))"), (.tangent, "tangent to \(name(j))"),
                                                  (.equal, "length = \(name(j)) length"), (.equal, "radius = \(name(j)) radius"), (.equal, "radius = -\(name(j)) radius")]
            if let kind = words.first(where: { label == "\(name(i)) \($0.1)" })?.0 { return Symbol(kind: kind, sides: [i, j]) }
            if sides[i].isStraight, sides[j].isStraight, let by = rest("\(name(i)) heading = \(name(j)) heading "), by.hasPrefix("+ ") || by.hasPrefix("- "), let degrees = Double(by.dropFirst(2)) {
                return Symbol(kind: .angle, sides: [i, j], degrees: by.hasPrefix("-") ? -degrees : degrees)
            }
        }
        return nil
    }

    // the corners at 90° between two lines, as a side and the next one: by a rule, or because the rules decide both directions
    public var rightAngles: [(Int, Int)] {
        let asked = rules.compactMap(symbol).filter { $0.kind == .perpendicular }.map(\.sides)
        return sides.indices.compactMap { i in
            guard let j = after(i), i != j, sides[i].isStraight, sides[j].isStraight, abs(cos(sides[j].heading - sides[i].heading)) <= 1e-5 else { return nil }
            return asked.contains { $0.contains(i) && $0.contains(j) } || ![i, j].contains { sides[$0].open.contains("direction") } ? (i, j) : nil
        }
    }

    // MARK: - what the code has for it. LetCAD only gets the numbers

    // what each side's size is in the code, `depth` in `base.length == depth`
    public func sizes(_ read: OutlineAnswer.Read) -> [OutlineAnswer.Size?] {
        sides.enumerated().map { i, side in
            guard !side.isCurve else { return nil }
            let start = "\(side.name) \(side.isStraight ? "length" : "radius") = "
            // only while the rule holds: a side that has another size isn't named after it
            for (rule, size) in zip(rules, read.rules) {
                if let size, rule.sides.contains(i), rule.label.hasPrefix(start), let n = Double(rule.label.dropFirst(start.count)), abs(abs(n) - side.size) < 2e-3 { return size }
            }
            return side.isStraight || !read.sides.indices.contains(i) ? nil : read.sides[i].radius
        }
    }

    // what the picked sides are called in the code, or will be; nil when one can't have a name
    public static func called(_ sides: [OutlineAnswer.Side]) -> [String]? {
        var called: [String] = []
        for side in sides {
            guard let name = side.called ?? side.free.first(where: { !called.contains($0) }) else { return nil }
            called.append(name)
        }
        return called
    }

    public struct Choice: Sendable, Equatable {
        public var kind: Symbol.Kind?
        public let title, code: String
        public var isThere = false  // the sketch has it already
    }

    // the rules that can be asked of the picked sides, one or two. called: what each is called in the code
    public func choices(_ picked: [Int], called: [String]) -> [Choice] {
        guard let i = picked.first, picked.count == called.count, picked.allSatisfy(sides.indices.contains) else { return [] }
        let said = rules.compactMap(symbol), a = sides[i], x = called[0]
        func rule(_ kind: Symbol.Kind, _ title: String, _ code: String) -> Choice {
            Choice(kind: kind, title: title, code: code, isThere: said.contains { s in s.kind == kind && s.sides.count == picked.count && picked.allSatisfy(s.sides.contains) })
        }
        func now(_ n: Double) -> String { Self.digits(n).replacingOccurrences(of: "−", with: "-") }
        func isRound(_ s: Side) -> Bool { s.kind == "arc" }
        let free = a.free ?? []
        guard picked.count == 2 else {
            var out = isRound(a) ? [] : [rule(.horizontal, "Horizontal", "\(x).horizontal"), rule(.vertical, "Vertical", "\(x).vertical")]
            // what it has now, to change after
            if !isRound(a), free.contains("direction") { out.append(Choice(title: "Set angle", code: "\(x).heading == \(now(atan2(sin(a.heading), cos(a.heading)) * 180 / .pi))")) }
            if i == 0, free.contains("start") { out.append(Choice(kind: .fixed, title: "Fix its start", code: "\(x).start == [\(now(a.start[0])), \(now(a.start[1]))]")) }
            if isRound(a), free.contains("radius"), !a.isStraight { out.append(Choice(title: "Set radius", code: "\(x).radius == \(now(1 / a.curvature))")) }
            if !isRound(a), free.contains("length") { out.append(Choice(title: "Set length", code: "\(x).length == \(now(a.length))")) }
            return out
        }
        let j = picked[1], b = sides[j], y = called[1]
        var out: [Choice] = []
        if !isRound(a), !isRound(b) {
            out = [rule(.parallel, "Parallel", "\(y).parallel(to: \(x))"), rule(.perpendicular, "Perpendicular", "\(y).perpendicular(to: \(x))"), rule(.equal, "Equal length", "\(y).length == \(x).length")]
        }
        // a radius is negative where an arc turns right
        if isRound(a), isRound(b) { out.append(rule(.equal, "Equal radius", "\(y).radius == \(a.curvature * b.curvature < 0 ? "-" : "")\(x).radius")) }
        if isRound(a) || isRound(b), after(i) == j || after(j) == i { out.append(rule(.tangent, "Tangent", "\(y).tangent(to: \(x))")) }
        return out
    }
}

extension FlatSketch {
    private struct Preview: Decodable { let sketches: [FlatSketch]? }
    // those of the model that have rules, from the instant preview's JSON
    public static func all(preview: Data) -> [FlatSketch] { (try? JSONDecoder().decode(Preview.self, from: preview))?.sketches ?? [] }
}

private func digits(_ n: Double) -> String { FlatSketch.digits(n) }

extension CodeSteps.Step {
    public var label: String { "\(file.replacingOccurrences(of: ".swift", with: "")), line \(line): \(starts ? "" : "after ")\(title)" }  // in the menu of the sketches

    // the lines, from 1, of the `Outline { rules }` that it is, or that its name stands for. code: of its file
    public func rules(in code: String) -> ClosedRange<Int>? {
        guard name == "Outline" else { return starts ? steps.last?.rules(in: code) : nil }
        let text = code.slice(utf16: from, to)
        return text.range(of: #"^Outline\s*(\([^)]*\))?\s*\{"#, options: .regularExpression) == nil ? nil : line...line + text.count { $0.isNewline }
    }
}
