import Foundation
import Testing
@testable import StudioCore

@Suite struct FlatSketchTests {
    private func side(_ name: String, as kind: String = "line", _ start: [Double], _ heading: Double, _ length: Double, _ curvature: Double = 0, free: [String] = [], line: Int) -> [String: Any] {
        ["name": name, "kind": kind, "start": start, "heading": heading, "length": length, "curvature": curvature, "free": free, "file": "Clip.swift", "line": line, "column": 9]
    }
    private func rule(_ label: String, _ sides: [Int], _ state: String = "holds") -> [String: Any] { ["label": label, "sides": sides, "state": state] }
    private func sketch(_ sides: [[String: Any]], _ rules: [[String: Any]] = [], ways: Int = 0, solved: Bool = true, mirror: String? = nil) throws -> FlatSketch {
        var one: [String: Any] = ["sides": sides, "rules": rules, "ways": ways, "notes": [], "solved": solved]
        if let mirror { one["mirror"] = mirror }
        return try #require(FlatSketch.all(preview: JSONSerialization.data(withJSONObject: ["tree": [:], "sketches": [one]])).first)
    }
    private var corner: [[String: Any]] {
        [side("base", [0, 0], 0, 20, line: 4), side("wall", [20, 0], .pi / 2, 10, line: 5), side("top", [20, 10], .pi, 20, free: ["length"], line: 6)]
    }

    @Test func linesAndSizes() throws {
        let s = try sketch([side("round", as: "arc", [5, 0], .pi / 2, 5 * .pi, 0.2, line: 3), side("base", [-5, 0], 0, 10, line: 4)])
        let last = s.sides[0].line2D.last!
        #expect(abs(last.x + 5) < 1e-9 && abs(last.y) < 1e-9 && s.sides[0].sizeText == "R5" && s.sides[1].sizeText == "10")
        #expect(abs(s.bounds.high.y - 5) < 0.01 && s.bounds.low.x == -5)
        #expect(FlatSketch.digits(-1.5) == "−1.5" && FlatSketch.digits(100) == "100" && FlatSketch.digits(-0.001) == "0")
        #expect(try sketch(corner, mirror: "y").bounds.low.x == -20)
    }

    @Test func whatItSays() throws {
        #expect(try sketch(corner, ways: 1).summary.text == "Needs 1 more rule")
        #expect(try sketch(corner).summary.text == "Fully decided")
        #expect(try sketch(corner, solved: false).summary.text == "Can’t be made")
        let s = try sketch(corner, [rule("base horizontal", [0], "twice"), rule("wall vertical", [1], "broken")])
        #expect(s.summary.text == "Has a rule too many" && s.state(of: 1) == .broken && s.state(of: 2) == .free && s.state(of: 0) == .plain)
        #expect(FlatSketch.label(0, of: [s, s]) == "Clip, line 4 (1 of 2)")
        let plain = FlatSketch(sides: s.sides, of: "after Circle", file: "Cup.swift", line: 9, isRuled: false, n: 1, count: 3, isMore: true)
        #expect(plain.isPlain && plain.notes.count == 2 && plain.notes[1].contains("number 2 of 3 or more") && FlatSketch.label(0, of: [plain]) == "Cup, line 9: after Circle")
    }

    @Test func symbols() throws {
        let s = try sketch(corner)
        func symbol(_ label: String, _ sides: [Int]) throws -> FlatSketch.Symbol? { s.symbol(try sketch(corner, [rule(label, sides)]).rules[0]) }
        #expect(try symbol("base heading = 180", [0])?.kind == .horizontal)
        #expect(try symbol("base heading = 30", [0]) == .init(kind: .angle, sides: [0], degrees: 30))
        #expect(try symbol("base start = (0, -2.5)", [0]) == .init(kind: .fixed, sides: [0], spot: "start"))
        #expect(try symbol("3 = wall end y", [1])?.kind == .fixedY)
        #expect(try symbol("wall perpendicular to base", [0, 1])?.sides == [1, 0])
        #expect(try symbol("top heading = wall heading - 45", [1, 2]) == .init(kind: .angle, sides: [2, 1], degrees: -45))
        #expect(try symbol("base length = 20", [0]) == nil)
        #expect(s.rightAngles.map { [$0.0, $0.1] } == [[0, 1], [1, 2]])
    }

    @Test func rulesToAdd() throws {
        let s = try sketch(corner, [rule("wall perpendicular to base", [1, 0]), rule("base length = 20", [0])])
        #expect(s.choices([0, 1], called: ["base", "wall"]).map(\.isThere) == [false, true, false])
        #expect(s.choices([2], called: ["top"]).map(\.code) == ["top.horizontal", "top.vertical", "top.length == 20"])
        #expect(s.choices([0, 1], called: ["base", "wall"])[0].code == "wall.parallel(to: base)")
        #expect(FlatSketch.called([.init(free: ["line", "line2"]), .init(free: ["line", "line2"])]) == ["line", "line2"])
        #expect(FlatSketch.called([.init()]) == nil)
        let depth = OutlineAnswer.Size(line: .init(file: "Clip.swift", line: 7), pieces: [.init(text: "depth", name: "depth")])
        #expect(s.sizes(.init(sides: [.init(), .init(), .init()], rules: [nil, depth])) == [depth, nil, nil])
    }
}

extension FlatSketchTests {
    private func layout(_ s: FlatSketch, sizes: [OutlineAnswer.Size?] = [], lit: FlatSketchLayout.Lit = .init()) -> FlatSketchLayout {
        FlatSketchLayout(s, sizes: sizes, in: .init(600, 500), lit: lit) { Double($0.count) * 7 }
    }

    @Test func whereItIsDrawn() throws {
        let s = try sketch(corner, [rule("base horizontal", [0]), rule("wall perpendicular to base", [1, 0]), rule("base start = (0, 0)", [0])])
        let made = layout(s)
        #expect(made.lines.count == 3 && made.labels.count == 3 && made.inside.count == 1)
        #expect(made.corners.map(\.isQuiet) == [false, true])  // the second no rule asks for
        #expect(Set(made.badges.map(\.rule)) == [0, 2])
        let base = made.lines[0].points, middle = (base[0] + base[1]) / 2
        #expect(base[0].y == base[1].y && made.labels.first { $0.side == 0 }!.runs[0].box.y > base[0].y)  // its name is under it, outside
        #expect(made.hit(middle) == .side(0) && made.hit(.init(3, 3)) == nil)
        #expect(made.hit(made.badges[0].box.middle) == .look(made.badges[0].rule, rule: made.badges[0].rule))
        // nothing covers anything else
        let boxes = made.labels.flatMap { $0.runs.map(\.box) } + made.badges.map(\.box)
        for i in boxes.indices { for j in boxes.indices where j > i { #expect(!boxes[i].meets(boxes[j]) || boxes[i].y == boxes[j].y) } }
    }

    @Test func aNamedSizeCanBeTyped() throws {
        let place = OutlineAnswer.Place(file: "Clip.swift", line: 1, column: 4, old: "20")
        let made = layout(try sketch(corner), sizes: [.init(line: place, pieces: [.init(text: "depth", name: "depth", at: place)]), .init(line: place, number: place), nil])
        let base = made.labels.first { $0.side == 0 }!, wall = made.labels.first { $0.side == 1 }!
        #expect(base.runs.map(\.text) == ["base ", "depth", " = ", "20"])
        #expect(made.hit(base.runs[1].box.middle) == .edit(.init(side: 0, name: "depth")) && made.hit(wall.runs[1].box.middle) == .edit(.init(side: 1, name: nil)))
    }

    @Test func itStaysStill() throws {
        let first = layout(try sketch(corner))
        var longer = corner
        longer[0]["length"] = 20.5
        let window = FlatSketchLayout.window(try sketch(longer), .init(600, 500), isNamed: false, was: first.window)
        #expect(window == first.window)
        longer[0]["length"] = 90.0
        #expect(FlatSketchLayout.window(try sketch(longer), .init(600, 500), isNamed: false, was: first.window) != first.window)
    }
}

private extension FlatSketchLayout.Box { var middle: SIMD2<Double> { .init(x + width / 2, y + height / 2) } }
