import Testing
@testable import Code2CADCore

// what the `code2cad:` comments in a model's code become: sliders, requirements, and nothing else
@Suite struct MarksTests {
    let code = """
        // code2cad: requirement wall(cup, cap) Print: Thinnest wall
        let thinnestWall = 1.2
        // code2cad: requirement gap(battery / cap, screw_*) Battery: Room
        let room = 0.4  // around the cell
        // code2cad: requirement Strap: Width
        let strapWidth: Double = 25
        // code2cad: requirement wall Print: Every part
        static let everyPart = 0.8

        struct Case {
            // code2cad: 1...4 Case: Wall
            var wall: Double = 2
            // code2cad: advanced 0...0.5 Case: Slip fit
            var fit: Double = 0.2
            var notMarked: Double = 3
            let alsoNotMarked = 1.5
        }
        """

    @Test func requirementsAreReadAndAreNeverSliders() throws {
        let scan = scanSizes(["Case.swift": code])
        #expect(scan.problems.isEmpty)
        #expect(scan.marks.map(\.key) == ["wall", "fit"])
        #expect(scan.requirements.map(\.key) == ["thinnestWall", "room", "strapWidth", "everyPart"])
        let wall = try #require(scan.requirements.first)
        #expect(wall.check == .wall && wall.parts == ["cup", "cap"] && wall.value == 1.2 && wall.group == "Print" && wall.label == "Thinnest wall" && wall.line == 1)
        let room = scan.requirements[1]
        #expect(room.check == .gap && room.parts == ["battery / cap", "screw_*"] && room.value == 0.4)
        #expect(scan.requirements[2].check == nil && scan.requirements[2].value == 25)
        #expect(scan.requirements[3].check == .wall && scan.requirements[3].parts.isEmpty)
    }

    @Test func advancedSizesAreMarked() {
        let scan = scanSizes(["Case.swift": code])
        #expect(scan.marks.map(\.advanced) == [false, true])
        #expect(scan.marks[1].min == 0 && scan.marks[1].max == 0.5 && scan.marks[1].label == "Slip fit")
    }

    @Test func wrongRequirementsAreExplained() {
        let scan = scanSizes(["Bad.swift": """
            // code2cad: requirement gap() Fit: Nothing
            let a = 1
            // code2cad: requirement Fit: A formula
            let b = 2 * a
            """])
        #expect(scan.requirements.isEmpty)
        #expect(scan.problems.count == 2)
    }
}
