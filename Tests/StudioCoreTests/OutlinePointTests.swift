import Foundation
import Testing
@testable import StudioCore

@Suite struct OutlinePointTests {
    private func points(_ outline: String, more: String = "", n: Int = 0) -> [OutlinePoint] {
        let texts = ["Clip.swift": "import LetCAD\n\nstruct Clip: Solid {\n    var body: some Solid {\n        \(outline)\n    }\n\(more)}\n"]
        return OutlinePoint.all(.init(file: "Clip.swift", n: n, count: StepSketch.ends(texts)["Clip.swift"]?.count ?? 0), in: texts)
    }
    private func said(_ points: [OutlinePoint]) -> [String] { points.map { $0.parts.map { "\($0.name)\($0.column == nil ? "~" : "=")\($0.text)" }.joined(separator: " ") } }
    private func line(_ from: [Double], _ to: [Double]) -> StepSketch.Side {
        .init(name: "line", kind: "line", start: from, heading: atan2(to[1] - from[1], to[0] - from[0]), length: hypot(to[0] - from[0], to[1] - from[1]), curvature: 0, points: nil, loop: 0)
    }

    @Test func plainNumbersAndWorkedOut() {
        let corners = points("Outline(corners: [\n            ([-94.5 + round, 117], r: 0),  // front, [1, 2]\n            (at(0, 0), r: 3.5),\n            ([-2.7, 92], 1.5),\n        ]).extruded(h: 3)")
        #expect(said(corners) == ["x~-94.5 + round y=117 r=0", "~at(0, 0) r=3.5", "x=-2.7 y=92 r=1.5"])
        #expect(corners[2].parts.map(\.line) == [7, 7, 7] && corners[2].parts.map(\.column) == [14, 20, 25])
    }

    @Test func theOtherWaysToDrawOne() {
        #expect(said(points("Outline([[0, 0], [length, 5], tip]).extruded(h: 3)")) == ["x=0 y=0", "x~length y=5", "~tip"])
        #expect(said(points("Outline(from: [0, -5], .corner([8, -5], r: 2), .arc(through: [12, 3], to: [10, 6]), .line(to: end)).extruded(h: 3)"))
            == ["x=0 y=-5", "x=8 y=-5 r=2", "x=12 y=3", "x=10 y=6", "~end"])
        #expect(said(points("Revolved(half)", more: "    var half: Outline { Outline([[0, 0], [4, 0], [4, 4]]) }\n")) == ["x=0 y=0", "x=4 y=0", "x=4 y=4"])
        #expect(points("Outline([[0, 0]] + notch).extruded(h: 3)").isEmpty && points("Circle(d: 5).extruded(h: 3)").isEmpty && points("Outline { Line(\"a\") }.extruded(h: 3)").isEmpty)
    }

    // the drawing starts elsewhere and goes round the other way, with its second corner round
    @Test func whereTheyAre() {
        let all = points("Outline(corners: [([0, 0], r: 0), ([0, top], r: 2), ([10, top], r: 0), ([10, 0], r: 0)]).extruded(h: 3)")
        let round = StepSketch.Side(name: "arc", kind: "arc", start: [2, 8], heading: .pi, length: .pi, curvature: 0.5, points: nil, loop: 0)
        let sides = [line([10, 0], [10, 8]), line([10, 8], [2, 8]), round, line([0, 6], [0, 0]), line([0, 0], [10, 0])]
        let at = OutlinePoint.placed(all, on: sides).map { $0.at?.map { ($0 * 1000).rounded() / 1000 + 0 } }
        #expect(at == [[0, 0], [0, 8], [10, 8], [10, 0]])
        // one more corner in the drawing than in the code: only those with both numbers
        #expect(OutlinePoint.placed(all, on: sides + [line([0, 0], [5, 5])]).map(\.at) == [[0, 0], nil, nil, [10, 0]])
    }

    @Test func theNextOnItsLineMoves() {
        var all = points("Outline([[0, 0], [10, 5], [10, 7]]).extruded(h: 3)")
        let before = all
        all.write("10.5", point: 1, part: 0)
        #expect(all[1].parts[0].text == "10.5" && all[1].parts[0].column == before[1].parts[0].column && all[0] == before[0])
        #expect(all[1].parts[1].column == before[1].parts[1].column! + 2 && all[2].parts[0].column == before[2].parts[0].column! + 2)
    }

    @Test func theMenuOfAModel() throws {
        let text = "import LetCAD\n\nstruct Clip: Solid {\n    var body: some Solid {\n        Box(9).cut(on: .top) { Circle(d: 4).at(x: 3) }.adding { half.extruded(h: 2) }\n    }\n    var half: Outline { Outline([[0, 0], [4, 0], [4, 4]]) }\n}\n"
        let parts = StepSketch.placed(CodeSteps.parts(texts: ["Clip.swift": text], layers: [("Clip", "Clip.swift", "struct Clip: Solid {"), ("Same", "Clip.swift", "struct Clip: Solid {")]), in: ["Clip.swift": text])
        #expect(parts.shapes.map(\.label) == ["Clip, line 7: Outline", "Clip, line 5: Circle"])
    }
}
