import Foundation
import Testing
@testable import Code2CADCore

@Suite struct NameStepTests {
    private let cover = """
        import LetCAD

        struct Cover: Solid {

            let color = "#e8994a"
            let wall = 2
            static let gap = 3 + 1
            var width = 60  // 10...200
            var half: Double = 3 * 2

            var inside: Double { width - 2 * 3 }

            var body: some Solid {
                // 3 here isn't a number of the code
                Box(width, 40, 3)
                    .fillet(3, edges: .vertical)
                    .cut(on: .top, depth: 3) { Circle(d: 2).at(x: -3) }
                for i in 0..<4 { Box(1).offset(x: i) }
            }
        }

        struct Lid: Solid {
            var body: some Solid { Box(3) }
        }

        """
    private var files: [(path: String, text: String)] { [("Cover.swift", cover)] }

    // the number at the end of what is written before it
    private func place(_ before: String) throws -> VariableEdit.Place {
        let lines = cover.components(separatedBy: "\n"), line = try #require(lines.firstIndex { $0.contains(before) })
        let found = try #require(lines[line].range(of: before))
        return .init(file: "Cover.swift", line: line, column: lines[line].utf16.distance(from: lines[line].startIndex, to: found.upperBound))
    }

    private func named(_ before: String, _ name: String, slider: Bool = false, also: [String] = []) throws -> String {
        let made = try VariableEdit.edits(try place(before), name: name, slider: slider, also: try also.map(place), in: files)
        #expect(made.edits.count == 1)
        let new = try #require(made.edits[0].applied(to: cover))
        #expect(made.edits[0].reversed.applied(to: new) == cover)
        #expect(new.contains(made.find))
        return new
    }

    @Test func suggestsANameAndAsksAboutTheOthers() throws {
        let look = try VariableEdit.look(place(".fillet("), in: files)
        #expect(look.owner == "Cover" && look.name == "rounding" && look.known.isEmpty)
        #expect(try look.others.map(\.place) == [place("Box(width, 40, "), place("depth: "), place("at(x: -")])
        #expect(look.others[0].text == "Box(width, 40, 3)")
        #expect(try VariableEdit.look(place("Box(width, "), in: files).name == "depth")
        #expect(try VariableEdit.look(place("Box(width, 40, "), in: files).name == "height")
        #expect(try VariableEdit.look(place("0..<"), in: files).name == "count")
        #expect(try VariableEdit.look(place("Circle(d: "), in: files) == .init(owner: "Cover", name: "diameter", known: ["wall"]))
    }

    @Test func writesTheNameAndTheConstant() throws {
        let new = try named(".fillet(", "rounding", also: ["at(x: -", "depth: "])
        #expect(new.contains("    let wall = 2\n    let rounding = 3\n"))
        #expect(new.contains(".fillet(rounding, edges: .vertical)") && new.contains("depth: .mm(rounding)) { Circle(d: 2).at(x: -rounding) }") && new.contains("Box(width, 40, 3)"))
    }

    @Test func aSliderACountAndASizeThatIsThere() throws {
        #expect(try named(".fillet(", "rounding", slider: true).contains("    var width = 60  // 10...200\n    var rounding = 3  // 0...10\n"))
        let count = try named("0..<", "ribs")
        #expect(count.contains("let ribs: Int = 4\n") && count.contains("0..<ribs {"))
        let known = try named("Circle(d: ", "wall")
        #expect(known == cover.replacing("Circle(d: 2)", with: "Circle(d: wall)"))
    }

    @Test func onlyWhereAPropertyCanBeUsed() throws {
        for before in ["let wall = ", "let gap = ", "var width = ", "var half: Double = "] {
            #expect(throws: (any Error).self, "\(before)") { try VariableEdit.look(place(before), in: files) }
        }
        for name in ["width", "body", "let", "2x", "a b", ""] {
            #expect(throws: (any Error).self, "\(name)") { try named(".fillet(", name) }
        }
    }
}
