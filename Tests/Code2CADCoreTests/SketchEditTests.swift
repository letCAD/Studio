import Foundation
import Testing
@testable import Code2CADCore

@Suite struct DrawStepTests {
    private let cup = "import LetCAD\n\nstruct Cup: Solid {\n\n    let color = \"#ffffff\"\n    var radius = 20  // 5...40\n\n    var body: some Solid {\n        Cylinder(r: radius, h: 40)\n            .hollow(wall: 2, open: .top)\n            .color(\"#5b8ec4\")\n    }\n}\n"
    private let cube = "import LetCAD\n\nstruct Cup: Solid {\n    var body: some Solid { Box(80) }\n}\n"

    // the file with the sketch, checked to go back to what it was
    private func draw(_ drawing: SketchEdit.Drawing, _ text: String) throws -> String {
        let made = try SketchEdit.edits(drawing, to: "Cup", in: [("Cup.swift", text)])
        let edit = try #require(made.edits.first), new = try #require(edit.applied(to: text))
        #expect(made.edits.count == 1 && edit.reversed.applied(to: new) == text)
        #expect(new.contains(made.find))
        return new
    }

    @Test func aCircleIsAddedWithItsSizes() throws {
        let text = try draw(.init(.add, on: .init(side: .top), size: 5, [.init(.circle, x: 8, width: 12)]), cup)
        #expect(text.contains("    var radius = 20  // 5...40\n    var bossDiameter = 12  // 1...30\n    var bossHeight = 5  // 1...10\n\n"))
        #expect(text.contains("open: .top)\n            .extrude(on: .top, h: bossHeight) { Circle(d: bossDiameter).at(x: 8) }\n            .color("))
    }

    @Test func numbersWithoutNames() throws {
        let text = try draw(.init(.cut, on: .init(side: .front), size: 2.5, variable: false, [.init(.rectangle, y: -3, width: 10, height: 4)]), cup)
        #expect(text == cup.replacing("open: .top)\n", with: "open: .top)\n            .cut(on: .front, depth: 2.5) { Rectangle(10, 4).at(y: -3) }\n"))
        let named = try draw(.init(.cut, on: .init(side: .front), size: 2.5, [.init(.rectangle, width: 10, height: 4)]), cup)
        #expect(named.contains(".cut(on: .front, depth: .mm(pocketDepth)) { Rectangle(pocketWidth, pocketLength) }"))
    }

    @Test func rightThrough() throws {
        let hole = [SketchEdit.Shape(.circle, width: 4)]
        #expect(try draw(.init(.cut, on: .init(side: .top), size: nil, variable: false, hole), cup).contains(".cut(on: .top) { Circle(d: 4) }"))
        #expect(try draw(.init(.cut, on: .init(side: .top), size: nil, hollows: true, variable: false, hole), cup).contains(".cut(on: .top, depth: .all) { Circle(d: 4) }"))
        #expect(try draw(.init(.cut, on: .init(side: .top, start: 3), size: 2, variable: false, hole), cup).contains(".cut(on: .top, start: 3, depth: 2) { Circle(d: 4) }"))
    }

    @Test func facesInsideAndSloped() throws {
        let hole = [SketchEdit.Shape(.circle, width: 4)]
        func header(_ place: SketchEdit.Place) throws -> String { try SketchEdit.edits(.init(.add, on: place, size: 3, variable: false, hole), to: "Cup", in: [("Cup.swift", cup)]).find }
        #expect(try header(.init(looks: .top, at: [.bottom])) == ".extrude(onFace: .facing(.top).at(.bottom), h: 3) { Circle(d: 4) }")
        #expect(try header(.init(facing: [0.57735, 0, 1])) == ".extrude(onFace: .facing([0.5774, 0, 1]), h: 3) { Circle(d: 4) }")
        #expect(try header(.init()) == ".extrude(onFace: .sloped, h: 3) { Circle(d: 4) }")
    }

    @Test func outlines() throws {
        let corner = SketchEdit.Shape(.outline, segments: [.init(to: [10, 0]), .init(to: [10, 5]), .init(to: [0, 0])])
        #expect(try draw(.init(.add, on: .init(side: .top), size: 3, variable: false, [corner]), cup).contains(".extrude(on: .top, h: 3) { Outline([[0, 0], [10, 0], [10, 5]]) }"))
        let round = SketchEdit.Shape(.outline, x: -10, y: -5, segments: [.init(to: [10, -5]), .init(to: [10, 5], through: [15, 0]), .init(to: [-10, 5]), .init(to: [-10, -5], through: [-15.0004, 0])])
        #expect(try draw(.init(.add, on: .init(side: .top), size: 3, variable: false, [round]), cup).contains("""
                    .extrude(on: .top, h: 3) {
                        Outline(
                            from: [-10, -5],
                            .line(to: [10, -5]),
                            .arc(through: [15, 0], to: [10, 5]),
                            .line(to: [-10, 5]),
                            .arc(through: [-15, 0], to: [-10, -5])
                        )
                    }
                    .color(
        """))
    }

    @Test func aShapeInAnotherIsAHole() throws {
        let ring = SketchEdit.Shape(.circle, x: 5, width: 20, holes: [.init(.circle, x: 5, width: 10)])
        #expect(try draw(.init(.add, on: .init(side: .top), size: 3, [ring]), cup).contains("                Circle(d: bossDiameter).at(x: 5).subtracting { Circle(d: bossDiameter2).at(x: 5) }\n            }\n"))
        // those as large share a name
        let row = [-10.0, 10].map { SketchEdit.Shape(.circle, x: $0, width: 4) }
        #expect(try draw(.init(.cut, on: .init(side: .top), size: nil, row), cup).contains("""
                    .cut(on: .top) {
                        Circle(d: cutoutDiameter).at(x: -10)
                        Circle(d: cutoutDiameter).at(x: 10)
                    }
        """))
    }

    @Test func aBodyOnOneLine() throws {
        let one = SketchEdit.Shape(.circle, width: 4)
        #expect(try draw(.init(.add, on: .init(side: .top), size: 3, variable: false, [one]), cube).contains("    var body: some Solid { Box(80).extrude(on: .top, h: 3) { Circle(d: 4) } }\n"))
        let two = try draw(.init(.add, on: .init(side: .top), size: 3, [one, .init(.circle, x: 9, width: 4)]), cube.replacing("\n", with: "\r\n"))
        #expect(two == "import LetCAD\n\nstruct Cup: Solid {\n    var bossDiameter = 4  // 1...10\n    var bossHeight = 3  // 1...10\n\n    var body: some Solid {\n        Box(80)\n            .extrude(on: .top, h: bossHeight) {\n                Circle(d: bossDiameter)\n                Circle(d: bossDiameter).at(x: 9)\n            }\n    }\n}\n".replacing("\n", with: "\r\n"))
    }

    @Test func namesThatAreTaken() throws {
        let one = SketchEdit.Drawing(.add, on: .init(side: .top), size: 3, [.init(.circle, width: 4)])
        let twice = try draw(one, draw(one, cup))
        #expect(twice.contains("{ Circle(d: bossDiameter) }") && twice.contains(".extrude(on: .top, h: bossHeight2) { Circle(d: bossDiameter2) }"))
    }

    @Test func whatCantBeDrawn() {
        func fails(_ drawing: SketchEdit.Drawing, _ text: String? = nil) -> Bool { (try? SketchEdit.edits(drawing, to: "Cup", in: [("Cup.swift", text ?? cup)])) == nil }
        #expect(fails(.init(.add, on: .init(side: .top), size: 3, [])))
        #expect(fails(.init(.add, on: .init(side: .top), size: nil, [.init(.circle, width: 4)])))
        #expect(fails(.init(.add, on: .init(side: .top), size: 0, [.init(.circle, width: 4)])))
        #expect(fails(.init(.add, on: .init(side: .top, start: 2), size: 3, [.init(.circle, width: 4)])))
        #expect(fails(.init(.add, on: .init(side: .top), size: 3, [.init(.circle, width: .nan)])))
        #expect(fails(.init(.add, on: .init(side: .top), size: 3, [.init(.outline, segments: [.init(to: [1])])])))
        #expect(fails(.init(.add, on: .init(side: .top), size: 3, [.init(.circle, width: 4)]), cup.replacing("Cylinder(", with: "Box(3)\n        Cylinder(")))
    }
}
