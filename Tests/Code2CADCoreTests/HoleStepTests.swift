import Foundation
import Testing
@testable import Code2CADCore

@Suite struct HoleStepTests {
    private let cup = "import LetCAD\n\nstruct Cup: Solid {\n\n    let color = \"#ffffff\"\n    let radius, wall: Double\n\n    var body: some Solid {\n        Cylinder(r: radius, h: 40)\n            .hollow(wall: wall, open: .top)\n            .color(\"#5b8ec4\")\n    }\n}\n"
    private let package = "targets: [.target(name: \"cup\", dependencies: [.product(name: \"LetCAD\", package: \"letCAD\")])]\n"

    // the file with the hole, checked to go back to what it was
    private func cut(_ hole: HoleStep.Hole, _ text: String, hasParts: Bool = false, package: String? = nil) throws -> [String: String] {
        let files = ["Cup.swift": text].merging(package.map { ["Package.swift": $0] } ?? [:]) { a, _ in a }
        let made = try HoleStep.edits(hole, to: "Cup", in: [("Cup.swift", text)], package: package.map { ("Package.swift", $0) }, hasParts: hasParts)
        #expect(made.file == "Cup.swift")
        var after = files
        for edit in made.edits {
            let new = try #require(edit.applied(to: files[edit.file]!))
            #expect(edit.reversed.applied(to: new) == files[edit.file])
            after[edit.file] = new
        }
        #expect(after["Cup.swift"]!.contains(made.find))
        return after
    }

    @Test func goesBeforeTheColour() throws {
        var hole = HoleStep.Hole(.circle, on: .front, width: 5)
        (hole.from, hole.y) = (.bottom, 6)
        #expect(try cut(hole, cup)["Cup.swift"] == cup.replacing("open: .top)\n", with: "open: .top)\n            .cut(on: .front, from: .bottom) { Circle(d: 5).at(y: 6) }\n"))
    }

    @Test func aSizeWithAName() throws {
        var hole = HoleStep.Hole(.circle, on: .bottom, width: 5)
        (hole.variable, hole.depth, hole.x) = (true, .all, -2.5)
        let text = try cut(hole, cup)["Cup.swift"]!
        #expect(text.contains("\n    let color = \"#ffffff\"\n    var hole = 5  // 1...10\n"))
        #expect(text.contains(".cut(on: .bottom, depth: .all) { Circle(d: hole).at(x: -2.5) }\n"))
    }

    @Test func theSameCutTakesTheNextOne() throws {
        var hole = HoleStep.Hole(.circle, on: .top, width: 5)
        hole.depth = .mm(3)
        let one = try cut(hole, cup)["Cup.swift"]!
        hole.x = 8
        let two = try cut(hole, one)["Cup.swift"]!
        #expect(two.contains("            .cut(on: .top, depth: 3) {\n                Circle(d: 5)\n                Circle(d: 5).at(x: 8)\n            }\n            .color("))
        hole.x = -8
        let three = try cut(hole, two.replacing("at(x: 8)", with: "at(x: 8)  // a comment"))["Cup.swift"]!
        #expect(three.contains("                Circle(d: 5).at(x: 8)  // a comment\n                Circle(d: 5).at(x: -8)\n            }\n"))
        hole.depth = .mm(4)
        #expect(try cut(hole, three)["Cup.swift"]!.contains("            }\n            .cut(on: .top, depth: 4) { Circle(d: 5).at(x: -8) }\n"))
    }

    @Test func screwsAndConnectorsComeFromParts() throws {
        var screw = HoleStep.Hole(.screw, on: .top, width: 2.9)
        screw.screw = 2.5
        let done = try cut(screw, cup, package: package)
        #expect(done["Cup.swift"]!.hasPrefix("import Parts\n") && done["Cup.swift"]!.contains("{ Circle(d: Metric.m2_5.clearance()) }"))
        #expect(done["Package.swift"] == package.replacing("\"letCAD\")]", with: "\"letCAD\"), .product(name: \"Parts\", package: \"letCAD\")]"))
        var port = HoleStep.Hole(.usbc, on: .back, width: 9.44)
        (port.height, port.upright, port.x) = (3.76, true, 4)
        #expect(try cut(port, cup, hasParts: true)["Cup.swift"]!.contains("{ USBC.cutout().rotated(90).at(x: 4) }"))
        // nowhere to say that it needs Parts
        #expect(try cut(port, cup)["Cup.swift"]!.contains("{ Slot(9.44, 3.76).rotated(90).at(x: 4) }"))
    }

    @Test func whatMattersOfTheCode() throws {
        #expect(try HoleStep.look("Cup", in: [("Cup.swift", cup)]) == .init(hollow: true, hollows: true))
        #expect(try HoleStep.look("Cup", in: [("Cup.swift", cup), ("A.swift", "// .mirrored\nlet a = Cup().rotated(90)")]).turns)
        let lid = "import LetCAD\nstruct Lid: Solid {\n    var body: some Solid { Box(3) }\n}\nstruct Room: Solid {\n    var body: some Solid { Cup().offset(z: 2) }\n}\n"
        #expect(try HoleStep.look("Lid", in: [("Cup.swift", cup), ("Lid.swift", lid)]) == .init())
        #expect(try HoleStep.look("Room", in: [("Cup.swift", cup), ("Lid.swift", lid)]) == .init(hollows: true))
        #expect(throws: (any Error).self) { try HoleStep.look("Nothing", in: [("Cup.swift", cup)]) }
        let two = cup.replacing("Cylinder(", with: "Box(3)\n        Cylinder(")
        #expect(throws: (any Error).self) { try HoleStep.edits(.init(.circle, on: .top, width: 5), to: "Cup", in: [("Cup.swift", two)], package: nil, hasParts: false) }
        #expect(throws: (any Error).self) { try HoleStep.edits(.init(.circle, on: .top, width: 0), to: "Cup", in: [("Cup.swift", cup)], package: nil, hasParts: false) }
    }

    @Test func aModelWithPartsIsMarkedToo() {
        #expect(EdgeStep.marking(cup.replacing("import LetCAD", with: "import Parts")).contains(".chamfer(0, file: \"code2cad-Cup\""))
    }
}
