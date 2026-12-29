import Foundation
import Testing
@testable import StudioCore

@Suite struct StepSketchTests {
    private func file(_ body: String, more: String = "") -> [String: String] {
        ["Cup.swift": "import LetCAD\n\nstruct Cup: Solid {\n    var body: some Solid {\n\(body)\n    }\n\(more)}\n"]
    }

    // the flat steps, in the order of the code
    private func flat(_ texts: [String: String]) throws -> [String] {
        let text = try #require(texts["Cup.swift"])
        let steps = Dictionary(CodeSteps.sketches(texts).map { ($0.to, $0) }) { a, _ in a }
        return (StepSketch.ends(texts)["Cup.swift"] ?? []).compactMap { steps[$0].map { text.slice(utf16: $0.from, $0.to) } }
    }

    // MARK: - which steps are flat

    @Test func untilItIsASolid() throws {
        #expect(try flat(file("        Rectangle(30, 20)\n            .fillet(3)\n            .subtracting { Circle(d: 5).at(x: 4) }\n            .extruded(h: 3)\n            .fillet(1)"))
            == ["Rectangle(30, 20)", ".fillet(3)", "Circle(d: 5)", ".at(x: 4)", ".subtracting { Circle(d: 5).at(x: 4) }"])
        #expect(try flat(file("        Box(20).at(x: 3).cut(on: .top) { Slot(8, 3).rotated(90) }")) == ["Slot(8, 3)", ".rotated(90)"])
    }

    @Test func names() throws {
        let half = "    var half: Outline { Outline(from: [0, 0], .line(to: [4, 0]), .line(to: [4, 4])) }\n    var foot: some Solid { Box(2) }\n"
        #expect(try flat(file("        Revolved(half)\n            .adding { foot }", more: half)) == ["half", "Outline(from: [0, 0], .line(to: [4, 0]), .line(to: [4, 4]))"])
        #expect(try flat(file("        let rim = Circle(d: 9).offset(by: 2)\n        rim.extruded(h: 3)")) == ["Circle(d: 9)", ".offset(by: 2)", "rim"])
        #expect(try flat(file("        Swept(Circle(d: 3), along: path)")) == ["Circle(d: 3)"])
        // of another struct
        let arms = "import LetCAD\n\nstruct Arms {\n    var outline: some Profile { Circle(d: 5) }\n}\n"
        #expect(try flat(file("        arms.outline.extruded(h: 3)", more: "    let arms: Arms\n").merging(["Arms.swift": arms]) { a, _ in a }) == ["arms.outline"])
    }

    @Test func notTheModelsOwn() throws {
        #expect(try flat(file("        Slot(3)").merging(["Slot.swift": "import LetCAD\n\nstruct Slot: Solid {\n    var body: some Solid { Box(2) }\n}\n"]) { a, _ in a }).isEmpty)
    }

    // MARK: - the program

    @Test func aCallAfterEach() throws {
        let texts = file("        Rectangle(30, 20)  // é 👍\n            .fillet(3)\n            .extruded(h: 3)\n            .hollow(wall: 1)")
        let marked = try #require(StepSketch.marked(texts)["Cup.swift"])
        #expect(marked.contains("Rectangle(30, 20).code2cadDrawn(\"Cup.swift 0\")  // é 👍\n            .fillet(3).code2cadDrawn(\"Cup.swift 1\")\n            .extruded(h: 3)\n"))
        // the calls aren't steps, so those that step back are the same ones
        #expect(StepBack.steps("Cup", in: ["Cup.swift": marked])?.map(\.name) == StepBack.steps("Cup", in: texts)?.map(\.name))
        #expect(try #require(StepBack.switching(["Cup.swift": marked], path: { $0 })["Cup.swift"]).contains("code2cadStep(\"Cup\", 3) {"))
    }

    @Test func otherNumbersAreTheSameShapes() throws {
        let place = StepSketch.Place(file: "Cup.swift", n: 1, count: 2)
        #expect(StepSketch.has(place, in: file("        Rectangle(30, 20).fillet(3).extruded(h: 3)")))
        #expect(StepSketch.has(place, in: file("        Rectangle(130, 20).fillet(3.5).extruded(h: 3)")))
        #expect(!StepSketch.has(place, in: file("        Rectangle(30, 20).extruded(h: 3)")))
        #expect(StepSketch.asked(place) == "Cup.swift 1")
    }

    // every flat step of the list can be asked for, and the code with the calls has the same steps
    @Test(arguments: StepBackTests.names) func theExamples(_ name: String) throws {
        let sources = StepBackTests.examples.appendingPathComponent("\(name)/Sources").path
        let paths = (FileManager.default.enumerator(atPath: sources)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(".swift") }
        let texts = try Dictionary(uniqueKeysWithValues: paths.map { ($0, try String(contentsOfFile: "\(sources)/\($0)", encoding: .utf8)) })
        let owners = Set(texts.values.flatMap { $0.matches(of: /(?m)^struct (\w+): Solid\b/).map { String($0.1) } }).sorted()
        let parts = StepSketch.placed(CodeSteps.parts(texts: texts, layers: owners.map { ($0, nil, "struct \($0)") }), in: texts)
        func all(_ steps: [CodeSteps.Step]) -> [CodeSteps.Step] { steps.flatMap { [$0] + all($0.steps) } }
        for step in parts.flatMap({ all($0.steps) }) {
            #expect(step.isSketch == (step.sketch != nil), "\(step.file) \(step.line) \(step.title)")
            if CodeSteps.flat.contains(step.name) { #expect(step.isSketch, "\(step.file) \(step.line) \(step.title)") }
        }
        let marked = StepSketch.marked(texts)
        for owner in owners { #expect(StepBack.steps(owner, in: marked)?.map(\.name) == StepBack.steps(owner, in: texts)?.map(\.name), "\(owner)") }
    }

    // MARK: - its sides

    private func edge(_ points: [(Double, Double)]) -> String { points.map { "\($0.0),\($0.1)" }.joined(separator: " ") }
    private func arc(_ x: Double, _ y: Double, _ r: Double, _ from: Double, _ to: Double) -> String {
        let angles: [Double] = (0...12).map { (from + (to - from) * Double($0) / 12) * Double.pi / 180 }
        return edge(angles.map { (a: Double) -> (Double, Double) in (x + r * cos(a), y + r * sin(a)) })
    }
    private func read(_ loops: [String]...) throws -> [StepSketch.Side] { try #require(StepSketch.sides(StepSketch.answer + loops.map { $0.joined(separator: ";") }.joined(separator: "|"))) }

    @Test func aRectangleWithAHole() throws {
        // one edge the other way round, and the circle in two halves
        let sides = try read([edge([(0, 0), (30, 0)]), edge([(30, 20), (30, 0)]), edge([(30, 20), (0, 20)]), edge([(0, 20), (0, 0)])], [arc(10, 10, 2.5, 0, 180), arc(10, 10, 2.5, 180, 360)])
        #expect(sides.map(\.name) == ["line 1", "line 2", "line 3", "line 4", "circle 5"])
        #expect(sides.map(\.loop) == [0, 0, 0, 0, 1])
        #expect(sides[1].start == [30, 0] && sides[1].length == 20)
        #expect(abs(sides[1].heading - Double.pi / 2) < 1e-9)
        #expect(abs(sides[4].curvature - 0.4) < 1e-6)
        #expect(abs(sides[4].length - 5 * Double.pi) < 1e-6)
    }

    @Test func clockwiseIsTurnedRound() throws {
        let sides = try read([edge([(0, 0), (0, 20)]), edge([(0, 20), (30, 20)]), edge([(30, 20), (30, 0)]), edge([(30, 0), (0, 0)])])
        #expect(sides.map(\.start) == [[0, 0], [30, 0], [30, 20], [0, 20]])
    }

    @Test func arcsAndCurves() throws {
        let curve = (0...10).map { (i: Int) -> (Double, Double) in (10 - Double(i), 5 + 0.03 * Double(i * i * (10 - i))) }
        let sides = try read([edge([(0, 0), (5, 0)]), edge([(5, 0), (10, 0)]), arc(10, 2.5, 2.5, -90, 90), edge(curve), edge([(0, 5), (0, 0)])])
        #expect(sides.map(\.kind) == ["line", "arc", "curve", "line"])  // the two in a line are one
        #expect(sides[0].length == 10)
        #expect(abs(sides[1].heading) < 1e-6)
        #expect(abs(sides[1].curvature - 0.4) < 1e-6)
        #expect(sides[2].points?.count == 11 && sides[1].points == nil)
    }

    @Test func otherLines() throws {
        #expect(StepSketch.sides("SKETCH\t{}") == nil)
        #expect(StepSketch.sides(StepSketch.answer) == [])
        #expect(StepSketch.sides(StepSketch.answer + "nan,1,0 2,x") == [])
    }
}
