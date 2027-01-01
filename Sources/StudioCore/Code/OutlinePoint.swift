import Foundation

// A point of an outline drawn from point to point, `([2, 92], r: 1.5)`, as the code has it, with the numbers that can be changed there.
// What is worked out, as in `[-94.5 + round, 117]` or `at(0, 0)`, is only shown
public struct OutlinePoint: Codable, Sendable, Equatable {
    public struct Part: Codable, Sendable, Equatable {
        public let name: String  // x, y or r, and nothing for a point that is worked out whole
        public var text: String
        public let line: Int  // from 0
        public var column: Int?  // in UTF-16, of a plain number
        var number: Double? { column == nil ? nil : Double(text) }
    }
    public let file: String
    public var parts: [Part]
    public var at: [Double]?  // where it is in the drawing, when that is clear: of a round corner, where its sides would meet

    public var isPlain: Bool { parts.contains { $0.column != nil } }

    // the code has others there by now
    public func isMoved(in text: String) -> Bool {
        let lines = text.components(separatedBy: "\n")
        return parts.contains { p in
            guard let column = p.column else { return false }
            return !lines.indices.contains(p.line) || lines[p.line].slice(utf16: column, column + p.text.utf16.count) != p.text
        }
    }

    // MARK: - read from the code

    // of the `Outline` at that place among the flat steps, or that a name there stands for. texts: as StepOff uncovers them
    public static func all(_ place: StepSketch.Place, in texts: [String: String]) -> [OutlinePoint] {
        guard let ends = StepSketch.ends(texts)[place.file], ends.indices.contains(place.n),
              var step = CodeSteps.sketches(texts).first(where: { $0.file == place.file && $0.to == ends[place.n] }) else { return [] }
        while step.starts, step.name != "Outline", let last = step.steps.last { step = last }
        guard step.starts, step.name == "Outline", let text = texts[step.file] else { return [] }
        let reader = PointReader(file: step.file, t: Units(EdgeEdit.masked(text)))
        return reader.outline(step.from + "Outline".utf16.count, step.to)
    }

    // MARK: - where they are

    // sides: of the outline as it is drawn. They can start at another corner than the code, and go the other way round
    public static func placed(_ points: [OutlinePoint], on sides: [StepSketch.Side]) -> [OutlinePoint] {
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-3 } ?? true }
        func number(_ p: OutlinePoint, _ name: String) -> Double? { p.parts.first { $0.name == name }?.number }
        var out = points
        for i in out.indices { if let x = number(out[i], "x"), let y = number(out[i], "y") { out[i].at = [x, y] } }
        let corners = corners(sides), n = corners.count
        guard n == points.count else { return out }
        let ways = [1, -1].flatMap { way in (0..<n).map { from in (0..<n).map { ((from + way * $0) % n + n) % n } } }
        let fitting = ways.filter { way in zip(points, way).allSatisfy { p, c in near(number(p, "x"), corners[c].x) && near(number(p, "y"), corners[c].y) } }
        guard fitting.count == 1, let way = fitting.first else { return out }
        for (i, c) in zip(out.indices, way) where out[i].at == nil { out[i].at = [corners[c].x, corners[c].y] }
        return out
    }

    // where the straight sides meet, or would without the rounding between them; none when it has other curves
    private static func corners(_ sides: [StepSketch.Side]) -> [SIMD2<Double>] {
        guard sides.allSatisfy({ $0.loop == 0 && ($0.kind == "line" || $0.kind == "arc") }) else { return [] }
        let lines = sides.indices.filter { sides[$0].kind == "line" }
        guard lines.count > 2 else { return [] }
        var out: [SIMD2<Double>] = []
        for (k, i) in lines.enumerated() {
            let j = lines[(k + 1) % lines.count], a = sides[i], b = sides[j], from = SIMD2(a.start[0], a.start[1]), to = SIMD2(b.start[0], b.start[1])
            let gap = (j - i + sides.count) % sides.count, turn = sin(b.heading - a.heading)
            guard gap < 3 else { return [] }
            if gap == 1 { out.append(to); continue }
            guard abs(turn) > 1e-6 else { return [] }
            let d = to - from, along = (d.x * sin(b.heading) - d.y * cos(b.heading)) / turn
            out.append(from + SIMD2(cos(a.heading), sin(a.heading)) * along)
        }
        return out
    }
}

extension [OutlinePoint] {
    // as the code is once a number is written there: what is after it on its line has moved
    public mutating func write(_ text: String, point: Int, part: Int) {
        guard indices.contains(point), self[point].parts.indices.contains(part), let column = self[point].parts[part].column else { return }
        let line = self[point].parts[part].line, more = text.utf16.count - self[point].parts[part].text.utf16.count
        self[point].parts[part].text = text
        for i in indices { for k in self[i].parts.indices where self[i].parts[k].line == line { if let c = self[i].parts[k].column, c > column { self[i].parts[k].column = c + more } } }
    }
}

private struct PointReader {
    let file: String
    let t: Units  // without comments

    // `(corners: [(point, r: 2), …])`, `([point, …])` or `(from: point, .line(to: point), .corner(point, r: 2), …)`
    func outline(_ open: Int, _ end: Int) -> [OutlinePoint] {
        guard let args = inside(open, end, "(") else { return [] }
        let first = args.first.map(unlabeled)
        if args.count == 1, let first, let all = inside(first.0, first.1, "[") {
            return all.map { one in inside(one.0, one.1, "(").map { points($0).first ?? point([]) } ?? point(part(one)) }
        }
        guard let first, text(args[0]).hasPrefix("from") else { return [] }
        return [point(part(first))] + args.dropFirst().flatMap { arg -> [OutlinePoint] in
            guard let open = (arg.0..<arg.1).first(where: { t.is($0, "(") }), let inner = inside(open, arg.1, "(") else { return [] }
            return points(inner)
        }
    }

    // the points among the arguments, a radius with the one before it
    private func points(_ args: [(Int, Int)]) -> [OutlinePoint] {
        var out: [OutlinePoint] = []
        for (n, arg) in args.enumerated() {
            let value = unlabeled(arg), isRadius = text(arg).hasPrefix("r:") || n > 0 && value.0 == arg.0 && inside(value.0, value.1, "[") == nil
            if isRadius, !out.isEmpty { out[out.count - 1].parts.append(one("r", value)) } else { out.append(point(part(value))) }
        }
        return out
    }

    private func point(_ parts: [OutlinePoint.Part]) -> OutlinePoint { .init(file: file, parts: parts) }
    private func part(_ at: (Int, Int)) -> [OutlinePoint.Part] {
        guard let two = inside(at.0, at.1, "["), two.count == 2 else { return [one("", at)] }
        return [one("x", two[0]), one("y", two[1])]
    }

    private func one(_ name: String, _ at: (Int, Int)) -> OutlinePoint.Part {
        let text = text(at), start = (0..<at.0).last { t.is($0, "\n") }.map { $0 + 1 } ?? 0
        return .init(name: name, text: text.replacing(/\s+/, with: " "), line: (0..<at.0).count { t.is($0, "\n") },
                     column: text.wholeMatch(of: /-?\d+(\.\d+)?/) == nil ? nil : at.0 - start)
    }

    private func text(_ at: (Int, Int)) -> String { String(decoding: t.u[at.0..<at.1], as: UTF16.self) }
    private func trimmed(_ from: Int, _ to: Int) -> (Int, Int) {
        var (a, b) = (from, to)
        while a < b, t.at(a)!.isWhitespace { a += 1 }
        while b > a, t.at(b - 1)!.isWhitespace { b -= 1 }
        return (a, b)
    }
    private func unlabeled(_ arg: (Int, Int)) -> (Int, Int) {
        guard let label = text(arg).prefixMatch(of: /\w+\s*:/) else { return arg }
        return trimmed(arg.0 + String(label.0).utf16.count, arg.1)
    }
    // what is between the brackets, when they are all there is
    private func inside(_ from: Int, _ to: Int, _ bracket: Character) -> [(Int, Int)]? {
        guard t.is(from, bracket), EdgeRules.closing(t, from) == to - 1 else { return nil }
        return EdgeRules.split(t, from + 1, to - 1).map { trimmed($0[0], $0[1]) }.filter { $0.0 < $0.1 }
    }
}

extension [CodeSteps.Part] {
    // the flat shapes drawn in the code of the model, each once, for the menu of its sketches: outlines first
    public var shapes: [CodeSteps.Step] {
        var seen: Set<String> = []
        func all(_ steps: [CodeSteps.Step]) -> [CodeSteps.Step] {
            steps.flatMap { step in
                let isShape = step.starts && ["Outline", "Rectangle", "Circle", "Slot", "Arch"].contains(step.name.prefix { $0 != "." })
                return (isShape && step.sketch.map { seen.insert(StepSketch.asked($0)).inserted } == true ? [step] : []) + all(step.steps)
            }
        }
        let found = flatMap { all($0.steps) }
        return found.filter { $0.name.hasPrefix("Outline") } + found.filter { !$0.name.hasPrefix("Outline") }
    }
}
