import Foundation

// Where everything of a flat sketch is drawn, in points of the view from its top: the lines, their names and sizes where there is
// room, and the rules as symbols. The browser page has the same in flat-sketch.js
public struct FlatSketchLayout: Sendable {
    public typealias Q = SIMD2<Double>
    public typealias Kind = FlatSketch.Kind

    // what of the sketch's plane is seen: its middle, the points to a millimetre, and how large the view is
    public struct Window: Sendable, Equatable { let middle: Q, scale: Double, size: Q }

    public struct Box: Sendable, Equatable {
        public var x, y, width, height: Double
        func meets(_ b: Box) -> Bool { x < b.x + b.width && b.x < x + width && y < b.y + b.height && b.y < y + height }
        func holds(_ p: Q) -> Bool { p.x >= x && p.x <= x + width && p.y >= y && p.y <= y + height }
    }

    public struct Edit: Sendable, Equatable {  // a size that can be typed: name is nil for a number written in the rule
        public let side: Int, name: String?
        public init(side: Int, name: String?) { (self.side, self.name) = (side, name) }
    }
    public struct Run: Sendable, Equatable {
        public enum Style: Sendable { case name, variable, size }
        public let text: String, style: Style
        public var edit: Edit?
        public var box: Box
    }
    public struct Line: Sendable { public let side: Int, points: [Q], state: Kind, isLit, isPicked: Bool }
    public struct Label: Sendable { public let side: Int; public var runs: [Run]; public let state: Kind, isLit: Bool }
    // look: the rule whose code a click shows. title: said while it is pointed at
    public struct Corner: Sendable {
        public let lines: [[Q]], state: FlatSketch.Rule.State
        public var rule, look: Int?
        public var isLit = false, isQuiet = false  // quiet: no rule asks for it, the others make it so
        public var from: [Q] = []  // where an angle is measured from
        public var text: (text: String, box: Box)?
        public var title = ""
    }
    public struct Badge: Sendable { public let rule: Int, kind: FlatSketch.Symbol.Kind, box: Box, state: FlatSketch.Rule.State, isLit: Bool }

    public private(set) var grid: [[Q]] = [], axes: [[Q]] = [], gridText = ""
    public private(set) var inside: [[Q]] = [], mirrored: [[Q]] = []
    public private(set) var lines: [Line] = [], labels: [Label] = [], dots: [Q] = [], points: [Point] = []
    public private(set) var corners: [Corner] = [], badges: [Badge] = []
    public let window: Window
    public struct Point: Sendable { public let n: Int, at: Q, isPlain, isLit: Bool }  // one of the code, isPlain: with numbers to change

    // what is pointed at: sides, and the rule when it is one
    public struct Lit: Sendable, Equatable {
        public var sides: Set<Int> = [], rule, point: Int?
        public init(sides: Set<Int> = [], rule: Int? = nil, point: Int? = nil) { (self.sides, self.rule, self.point) = (sides, rule, point) }
    }

    // It stays still while a slider moves, and is fitted again only when the sketch leaves it or gets small in it
    static func window(_ sketch: FlatSketch, _ size: Q, isNamed: Bool, was: Window?) -> Window {
        let (low, high) = sketch.bounds, w = max(high.x - low.x, 1e-3), h = max(high.y - low.y, 1e-3)
        let beside = sketch.isPlain ? 56 : min(isNamed ? 140 : 100, size.x / 5), above = 48.0, below = 92.0  // room for the names, and for the rules to add at the foot
        let fits = min(max(size.x - 2 * beside, 40) / w, max(size.y - above - below, 40) / h)
        if let was, was.size == size, was.scale > fits * 0.45 {
            let half = Q(size.x - beside, size.y - above) / 2 / was.scale
            if low.x >= was.middle.x - half.x, high.x <= was.middle.x + half.x, low.y >= was.middle.y - half.y, high.y <= was.middle.y + half.y { return was }
        }
        return Window(middle: Q((low.x + high.x) / 2, (low.y + high.y) / 2 - (below - above) / 2 / fits), scale: fits, size: size)
    }

    // what a click on a side's number changes; nil for a sum of names
    public static func edit(_ side: Int, _ size: OutlineAnswer.Size?) -> Edit? {
        guard let size else { return nil }
        if size.number != nil { return Edit(side: side, name: nil) }
        return size.pieces.count == 1 ? size.pieces[0].name.map { Edit(side: side, name: $0) } : nil
    }

    // sizes: what each is in the code. wide: of a text, in points. without: a side whose size is being typed over its label
    public init(_ sketch: FlatSketch, sizes: [OutlineAnswer.Size?], in size: Q, was: Window? = nil, lit: Lit = Lit(), picked: [Int] = [], without: Int? = nil, wide: (String) -> Double) {
        let window = Self.window(sketch, size, isNamed: sizes.contains { $0 != nil }, was: was)
        self.window = window
        guard !sketch.sides.isEmpty else { return }
        func at(_ p: Q) -> Q { Q(size.x / 2 + (p.x - window.middle.x) * window.scale, size.y / 2 - (p.y - window.middle.y) * window.scale) }
        func isLit(_ rule: Int) -> Bool { lit.rule == rule || lit.rule == nil && sketch.rules[rule].sides.contains(where: lit.sides.contains) }
        let height = 16.0

        let rough = 28 / window.scale, ten = pow(10, floor(log10(rough))), step = [1, 2, 5, 10].map { $0 * ten }.first { $0 >= rough } ?? 10 * ten
        for k in 0..<2 {
            let half = size[k] / 2 / window.scale
            for i in Int(((window.middle[k] - half) / step).rounded(.up))...max(Int(((window.middle[k] - half) / step).rounded(.up)), Int(((window.middle[k] + half) / step).rounded(.down))) {
                let v = at(Q(repeating: Double(i) * step))[k], line = k == 0 ? [Q(v, 0), Q(v, size.y)] : [Q(0, v), Q(size.x, v)]
                if i == 0 { axes.append(line) } else { grid.append(line) }
            }
        }
        gridText = "grid \(FlatSketch.digits(step)) mm"

        let sides = sketch.sides.map(\.line2D), drawn = sides.map { $0.map(at) }
        let half = sketch.mirror == nil ? [] : sides.reversed().map { sketch.mirrored($0).reversed() as [Q] }
        let outline = sides.flatMap { $0 } + half.flatMap { $0 }
        mirrored = half.map { $0.map(at) }
        if sketch.solved {
            if sketch.isPlain {
                for loop in Set(sketch.sides.map(\.loop)).sorted(by: { ($0 ?? 0) < ($1 ?? 0) }) { inside.append(sides.indices.filter { sketch.sides[$0].loop == loop }.flatMap { drawn[$0] }) }
            } else { inside = [outline.map(at)] }
        }
        // names go on the outside: on the right of a side when the outline goes round counterclockwise
        let isLeft = sketch.isPlain || outline.indices.reduce(0) { $0 + SketchShape.cross(outline[$1], outline[($1 + 1) % outline.count]) } >= 0
        func long(_ i: Int) -> Double { sketch.sides[i].isCircle ? 2 * sketch.sides[i].radius * window.scale : SketchShape.far(drawn[i].first!, drawn[i].last!) }
        lines = drawn.indices.map { Line(side: $0, points: drawn[$0], state: sketch.state(of: $0), isLit: lit.sides.contains($0), isPicked: picked.contains($0)) }
        points = sketch.points.enumerated().compactMap { n, p in p.at.map { Point(n: n, at: at(Q($0[0], $0[1])), isPlain: p.isPlain, isLit: lit.point == n) } }
        dots = drawn.indices.filter { !sketch.sides[$0].isCircle }.map { drawn[$0][0] } + (sketch.mirror == nil ? [] : [drawn.last!.last!])

        // MARK: the corners and the places of the badges

        struct Wanted { let places: [Q]; let rules: [(rule: Int, kind: FlatSketch.Symbol.Kind)]; let isNeeded: Bool }  // places: the middle of the badge
        var wanted: [Wanted] = [], beside: [[(rule: Int, kind: FlatSketch.Symbol.Kind)]] = sides.map { _ in [] }
        let right = sketch.rightAngles, said = sketch.rules.enumerated().compactMap { n, r in sketch.symbol(r).map { (rule: n, symbol: $0) } }
        // beside a side at a share of its length, inside or out, and further off it by some points
        func around(_ i: Int, _ shares: [Double], _ count: Int) -> [Q] {
            [(1.0, 0.0), (-1, 0), (-1, 18), (-1, 36), (1, 18)].flatMap { inward, further in
                shares.map { share in
                    let side = sketch.sides[i], along = side.length * share, a = side.heading + side.curvature * along + (isLeft ? 1 : -1) * .pi / 2
                    let p = at(side.isCurve ? sides[i][Int(share * Double(sides[i].count - 1))] : side.at(along))
                    let off = (6 + abs(cos(a)) * Double(count) * 8.5 + abs(sin(a)) * 8.5 + further) * inward
                    return p + Q(cos(a), -sin(a)) * off
                }
            }
        }
        for (i, j) in right {
            let rule = said.first { $0.symbol.kind == .perpendicular && $0.symbol.sides.contains(i) && $0.symbol.sides.contains(j) }?.rule
            let size = min(11, long(i) / 2.5, long(j) / 2.5)
            guard size >= 4 else { continue }
            let p = drawn[j][0], a = sketch.sides[i].heading, b = sketch.sides[j].heading, back = Q(-cos(a), sin(a)) * size, on = Q(cos(b), -sin(b)) * size
            // an angle no rule asks for shows the last rule that gives one of the two its direction
            let from = rule ?? said.last { [.horizontal, .vertical, .parallel, .perpendicular, .angle].contains($0.symbol.kind) && ($0.symbol.sides.contains(i) || $0.symbol.sides.contains(j)) }?.rule
            corners.append(Corner(lines: [[p + back, p + back + on, p + on]], state: rule.map { sketch.rules[$0].state } ?? .holds, rule: rule, look: from,
                                  isLit: rule.map(isLit) ?? (lit.rule == nil && lit.sides.contains(i) && lit.sides.contains(j)), isQuiet: rule == nil,
                                  title: rule.map { sketch.rules[$0].label } ?? "\(sketch.sides[i].name) and \(sketch.sides[j].name) at 90°"))
        }
        for (rule, s) in said {
            let i = s.sides[0], state = sketch.rules[rule].state, title = sketch.rules[rule].label
            switch s.kind {
            case .fixed, .fixedX, .fixedY:
                let side = sketch.sides[i], isMiddle = s.spot == "center"
                if isMiddle && side.isStraight { continue }
                let p = isMiddle ? at(side.from + Q(-sin(side.heading), cos(side.heading)) / side.curvature) : s.spot == "start" ? drawn[i].first! : drawn[i].last!
                if isMiddle { corners.append(Corner(lines: [[p - Q(5, 0), p + Q(5, 0)], [p - Q(0, 5), p + Q(0, 5)]], state: state, rule: rule, look: rule, isLit: isLit(rule), title: title)) }
                let off = [Q(-1, 1), Q(1, 1), Q(-1, -1), Q(1, -1), Q(0, 1), Q(0, -1), Q(-1, 0), Q(1, 0)]
                wanted.append(Wanted(places: [0.0, 14].flatMap { far in off.map { p + $0 * Q(14.5 + far, 15 + far) } }, rules: [(rule, s.kind)], isNeeded: isLit(rule)))
            case .angle:
                // drawn where the side starts, from +x; or in the corner of the two when they touch
                let j = s.sides.count > 1 ? s.sides[1] : nil
                let touch = j.flatMap { j in sketch.after(j) == i ? (j, i) : sketch.after(i) == j ? (i, j) : nil }
                let second = touch?.1 ?? i, radius = min(26, long(second) / 2, touch.map { long($0.0) / 2 } ?? .infinity)
                guard j == nil || touch != nil, radius >= 10, let degrees = s.degrees else { for i in s.sides { beside[i].append((rule, .angle)) }; continue }
                var from = 0.0, turn = degrees.truncatingRemainder(dividingBy: 360) * .pi / 180
                if let touch {  // from the end of the first back along it, the short way round to the second
                    from = sketch.sides[touch.0].heading + .pi
                    turn = atan2(sin(sketch.sides[second].heading - from), cos(sketch.sides[second].heading - from))
                }
                let p = drawn[second][0], middle = from + turn / 2, across = cos(middle), text = FlatSketch.digits(touch == nil ? degrees : abs(turn) * 180 / .pi) + "°", w = wide(text)
                let place = p + Q(across * (radius + 7), -sin(middle) * (radius + 11))
                corners.append(Corner(lines: [(0...24).map { let a = from + turn * Double($0) / 24; return p + Q(cos(a), -sin(a)) * radius }], state: state, rule: rule, look: rule, isLit: isLit(rule),
                                      from: touch == nil ? [p, p + Q(radius + 8, 0)] : [], text: (text, Box(x: place.x - (across > 0.35 ? 0 : across < -0.35 ? w : w / 2), y: place.y - height / 2, width: w, height: height)), title: title))
            case .perpendicular where right.contains { $0.0 == i && $0.1 == s.sides[1] || $0.1 == i && $0.0 == s.sides[1] }: continue
            case .tangent:  // at the one that starts where they touch
                wanted.append(Wanted(places: around(sketch.after(s.sides[1]) == i ? i : s.sides[1], [0], 1), rules: [(rule, .tangent)], isNeeded: isLit(rule)))
            default: for i in s.sides { beside[i].append((rule, s.kind)) }
            }
        }
        for (i, rules) in beside.enumerated() where !rules.isEmpty {
            let isNeeded = rules.contains { isLit($0.rule) }
            if long(i) < 16, sketch.sides[i].isStraight, !isNeeded { continue }
            wanted.append(Wanted(places: around(i, [0.5, 0.3, 0.7], rules.count), rules: rules, isNeeded: isNeeded))
        }

        // MARK: the names. Where they would cover each other the longer side's is kept; pointing at a side shows its own

        var kept = corners.compactMap { $0.text?.box }
        let order = sides.indices.filter { $0 != without && (long($0) >= 16 || lit.sides.contains($0) || !sketch.sides[$0].isStraight) }
        for i in order.sorted(by: { (lit.sides.contains($0) ? 1 : 0, long($0), -$0) > (lit.sides.contains($1) ? 1 : 0, long($1), -$1) }) {
            let side = sketch.sides[i], line = drawn[i], size0 = sizes.indices.contains(i) ? sizes[i] : nil
            let out = side.heading + side.curvature * side.length / 2 + (isLeft ? -1 : 1) * .pi / 2, across = cos(out)
            let p = side.isStraight ? (line[0] + line[1]) / 2 : line[line.count / 2]
            let name: [(String, Run.Style, Edit?)] = sketch.isPlain ? [] : [("\(side.name) ", .name, nil)], number: [(String, Run.Style, Edit?)] = [(side.sizeText, .size, Self.edit(i, size0))]
            var variable: [(String, Run.Style, Edit?)] = [], most = 25
            for piece in size0?.pieces ?? [] {  // cut short
                guard piece.text.count <= most else { variable.append(("\(piece.text.prefix(max(most, 0)))…", .variable, nil)); break }
                variable.append((piece.text, .variable, piece.name.map { Edit(side: i, name: $0) }))
                most -= piece.text.count
            }
            if !variable.isEmpty { variable.append((" = ", .size, nil)) }
            func placed(_ all: [(String, Run.Style, Edit?)]) -> (runs: [Run], box: Box) {
                let widths = all.map { wide($0.0) }, w = widths.reduce(0, +), x = p.x + across * 10 - (across > 0.35 ? 0 : across < -0.35 ? w : w / 2), y = p.y - sin(out) * 14 - height / 2
                var at = x
                return (zip(all, widths).map { one, w in defer { at += w }; return Run(text: one.0, style: one.1, edit: one.2, box: Box(x: at, y: y, width: w, height: height)) }, Box(x: x, y: y, width: w, height: height))
            }
            var label = placed(name + variable + number)
            func covers() -> Bool { kept.contains(where: label.box.meets) }
            if covers() || label.box.x < 0 || label.box.x + label.box.width > size.x { label = placed(name + number) }  // the number alone may fit
            if covers() { continue }
            kept.append(label.box)
            labels.append(Label(side: i, runs: label.runs, state: sketch.state(of: i), isLit: lit.sides.contains(i)))
        }

        // MARK: each badge where there is room for it, off the lines if it can be; pointing at its rule or side shows one that has none

        for c in corners where c.text == nil {
            let all = c.lines.flatMap { $0 }, low = all.reduce(all[0], pointwiseMin), high = all.reduce(all[0], pointwiseMax)
            kept.append(Box(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y))
        }
        let marks = drawn.flatMap { line in
            zip(line, line.dropFirst()).flatMap { a, b in
                let n = max(Int((SketchShape.far(a, b) / 6).rounded(.up)), 1)
                return (0...n).map { a + (b - a) * Double($0) / Double(n) }
            }
        }
        for one in wanted.filter(\.isNeeded) + wanted.filter({ !$0.isNeeded }) {
            let w = Double(one.rules.count) * 17, boxes = one.places.map { Box(x: $0.x - w / 2, y: $0.y - 8.5, width: w, height: 17) }
            let free = boxes.filter { b in b.x > 0 && b.y > 0 && b.x + w < size.x && b.y + 17 < size.y && !kept.contains(where: b.meets) }
            guard let box = free.first(where: { b in !marks.contains(where: b.holds) }) ?? free.first ?? (one.isNeeded ? boxes.first : nil) else { continue }
            kept.append(box)
            badges += one.rules.enumerated().map { n, r in
                Badge(rule: r.rule, kind: r.kind, box: Box(x: box.x + Double(n) * 17 + 0.5, y: box.y + 0.5, width: 16, height: 16), state: sketch.rules[r.rule].state, isLit: isLit(r.rule))
            }
        }
    }

    // MARK: - what is at a point

    // look: a click shows where that rule is written. Lit is what it lights, which a corner without a rule of its own doesn't
    public enum Hit: Sendable, Equatable { case edit(Edit), look(Int, rule: Int?), side(Int), point(Int) }
    public func hit(_ p: Q) -> Hit? {
        if let near = points.map({ ($0.n, SketchShape.far($0.at, p)) }).min(by: { $0.1 < $1.1 }), near.1 < 9 { return .point(near.0) }
        for label in labels { if let edit = label.runs.first(where: { $0.edit != nil && $0.box.holds(p) })?.edit { return .edit(edit) } }
        if let badge = badges.first(where: { $0.box.holds(p) }) { return .look(badge.rule, rule: badge.rule) }
        func away(_ line: [Q]) -> Double { SketchShape.distance(p, line + line.reversed().dropFirst().dropLast()) }
        if let corner = corners.first(where: { c in c.look != nil && (c.text?.box.holds(p) == true || c.lines.contains { away($0) < 5 }) }) { return .look(corner.look!, rule: corner.rule) }
        guard let near = lines.map({ ($0.side, away($0.points)) }).min(by: { $0.1 < $1.1 }), near.1 < 8 else { return nil }
        return .side(near.0)
    }
}
