import Foundation
import Testing
@testable import Code2CADCore

@Suite struct PullStepTests {
    private let cover = """
        import LetCAD

        struct Cover: Solid {
            let color = "#e8994a"
            let wall = 2
            var body: some Solid {
                Box(60, 40, 20)
                    .fillet(3, edges: .vertical)
                    .rotated(45)
                for i in 0..<4 { Box(2 * wall).offset(x: -5) }
                foot
            }
            var foot: some Solid { Cylinder(d: 12.5, h: 6) }
        }

        struct Lid: Solid {
            var body: some Solid {
                Box(30)
                    .color("#5b8ec4")
            }
        }

        """
    private var files: [(path: String, text: String)] { [("Cover.swift", cover)] }

    @Test func findsTheNumbersOfAStructNearestFirst() {
        let numbers = PushPullEdit.numbers(file: "Cover.swift", line: 7, owner: "Lid", in: files)
        #expect(numbers.map(\.text) == ["60", "40", "20", "3", "5", "12.5", "6"])  // no angle, count or factor
        #expect(numbers.map(\.name) == ["width", "depth", "height", "rounding", "xOffset", "diameter", "height"])
        #expect(numbers.map(\.near) == [true, true, true, false, false, false, false])
        #expect(numbers[0].key == "number:Cover.swift:6:12" && numbers[0].line == 6 && numbers[0].column == 12)
        // without a line, or on one without a number: the struct
        #expect(PushPullEdit.numbers(file: nil, line: nil, owner: "Lid", in: files).map(\.text) == ["30"])
        #expect(PushPullEdit.numbers(file: "Cover.swift", line: 14, owner: "Lid", in: files).first?.text == "12.5")
    }

    @Test func triesANumberCloseToIt() throws {
        let texts = ["Cover.swift": cover]
        let tried = try #require(PushPullEdit.nudged("number:Cover.swift:6:20", in: texts).first)
        #expect(tried.text == cover.replacing("Box(60, 40, 20)", with: "Box(60, 40, 20.8000)") && abs(tried.by - 0.8) < 1e-9)
        #expect(PushPullEdit.nudged("number:Cover.swift:6:21", in: texts).isEmpty)
        #expect(PushPullEdit.nudged("number:Other.swift:6:20", in: texts).isEmpty)
        #expect(PushPullEdit.nudged("side", in: texts).isEmpty)
    }

    private func pulled(_ json: String) throws -> String { try PushPullEdit.call(try JSONDecoder().decode(PushPullEdit.Face.self, from: Data(json.utf8))) }

    @Test func writesTheFaceAlone() throws {
        #expect(try pulled(#"{"by": 5, "on": "top", "shape": {"kind": "rectangle", "x": 0, "y": -2.5, "width": 60, "height": 40, "radius": 3}}"#)
            == ".extrude(on: .top, h: 5) { Rectangle(60, 40).fillet(3).at(y: -2.5) }")
        #expect(try pulled(#"{"by": -1.25, "facing": "top", "at": "bottom", "shape": {"kind": "circle", "x": 0, "y": 0, "width": 12}, "openings": [{"kind": "slot", "x": 1, "y": 0, "width": 6, "height": 3, "upright": true}, {"kind": "circle", "x": -3, "y": 0, "width": 2}]}"#)
            == ".cut(onFace: .facing(.top).at(.bottom), depth: 1.25) { Circle(d: 12).subtracting { Slot(6, 3).rotated(90).at(x: 1); Circle(d: 2).at(x: -3) } }")
        #expect(try pulled(#"{"by": 2, "sloped": true, "shape": {"kind": "corners", "points": [[0, 0], [10, 0], [5, 8.5]]}}"#)
            == ".extrude(onFace: .sloped, h: 2) { Outline([[0, 0], [10, 0], [5, 8.5]]) }")
        #expect(try pulled(#"{"by": 2, "direction": [0, -0.8, 0.6], "shape": {"kind": "slot", "x": 0, "y": 0, "width": 9, "height": 3}}"#)
            == ".extrude(onFace: .facing([0, -0.8, 0.6]), h: 2) { Slot(9, 3) }")
        #expect(try pulled(#"{"by": 2, "facing": "top", "over": 700, "shape": {"kind": "circle", "x": 0, "y": 0, "width": 40}}"#)
            == ".extrude(onFace: .facing(.top).and(Faces { $0.area > 700 }), h: 2) { Circle(d: 40) }")
        #expect(try pulled(#"{"by": 2, "on": "back", "shape": {"kind": "corners", "points": [[0, 0], [10, 0], [5, 8]], "radii": [2, 0, 0]}}"#)
            == ".extrude(on: .back, h: 2) { Outline(corners: [([0, 0], r: 2), ([10, 0], r: 0), ([5, 8], r: 0)]) }")
        #expect(try pulled(#"{"by": 2, "on": "left", "shape": {"kind": "path", "points": [[5, 0], [0, 5], [-5, 0], [5, 0]], "arcs": [true, false]}}"#)
            == ".extrude(on: .left, h: 2) { Outline(from: [5, 0], .arc(through: [0, 5], to: [-5, 0])) }")
        #expect(throws: (any Error).self) { try pulled(#"{"by": 2, "on": "left", "shape": {"kind": "path", "points": [[5, 0], [0, 5], [-5, 0]], "arcs": [true, true]}}"#) }
        #expect(throws: (any Error).self) { try pulled(#"{"by": 2, "shape": {"kind": "circle", "x": 0, "y": 0, "width": 9}}"#) }
        #expect(throws: (any Error).self) { try pulled(#"{"by": 2, "on": "top", "shape": {"kind": "corners", "points": [[0, 0]]}}"#) }
    }

    @Test func goesInTheBodyBeforeTheColour() throws {
        let face = try JSONDecoder().decode(PushPullEdit.Face.self, from: Data(#"{"by": 5, "on": "top", "shape": {"kind": "rectangle", "x": 0, "y": 0, "width": 30, "height": 30}}"#.utf8))
        let made = try PushPullEdit.edits(face, to: "Lid", in: files), new = try #require(made.edits.first?.applied(to: cover))
        #expect(new == cover.replacing("Box(30)\n", with: "Box(30)\n            .extrude(on: .top, h: 5) { Rectangle(30, 30) }\n"))
        #expect(made.edits[0].reversed.applied(to: new) == cover)
        #expect(throws: (any Error).self) { try PushPullEdit.edits(face, to: "Cover", in: files) }  // several solids
    }
}
