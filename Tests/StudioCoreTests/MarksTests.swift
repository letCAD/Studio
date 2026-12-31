import Testing
@testable import StudioCore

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

    @Test func shortTagsTakeTheirGroupFromTheTypeAround() {
        let scan = scanSizes(["Cube.swift": """
            // requirement: Loose
            let loose = 3.0
            struct Cube {
                struct Hole {
                    // requirement: Depth
                    let depth: Double = 8
                }
                // requirement: Side
                let side: Double = 40
                // requirement: wall(cube, lid_*) Print: Thinnest wall
                let wall = 1.2
                // requirement: gap(cube / lid) Room
                let room = 0.4
                // size: 0...15 Edge rounding
                var rounding: Double = 7
                // size: 3, 4, 6 Screw: Diameter
                public var screw: Double = 4
                // toggle: Label
                var label: Double = 1
                // advanced: 0...0.5 Slip fit
                var fit: Double = 0.2
                // advanced: toggle Vent
                var vent: Double = 0
                // color: lid, lid_*
                var accent = "#e8994a"
                // color
                let other = "#5b8ec4"
            }
            // requirement: After
            let after = 2
            """])
        #expect(scan.problems.isEmpty)
        #expect(scan.requirements.map { "\($0.group): \($0.label)" } == ["Requirements: Loose", "Hole: Depth", "Cube: Side", "Print: Thinnest wall", "Cube: Room", "Requirements: After"])
        #expect(scan.requirements.map(\.check) == [nil, nil, nil, .wall, .gap, nil])
        #expect(scan.requirements[3].parts == ["cube", "lid_*"] && scan.requirements[4].parts == ["cube / lid"])
        #expect(scan.marks.map { "\($0.owner) \($0.group): \($0.label)" } == ["Cube Cube: Edge rounding", "Cube Screw: Diameter", "Cube Cube: Label", "Cube Cube: Slip fit", "Cube Cube: Vent"])
        #expect(scan.marks.map(\.advanced) == [false, false, false, true, true])
        #expect(scan.marks.map(\.toggle) == [false, false, true, false, true])
        #expect(scan.marks[1].choices == [3, 4, 6])
        #expect(scan.colors.map(\.parts) == [["lid", "lid_*"], []])
    }

    // a problem stops the build, so comments that only look like a tag must be left alone
    @Test func ordinaryCommentsAreNotShortTags() {
        let scan = scanSizes(["Prose.swift": """
            struct Plate {
                // requirement: a blank line comes between

                let blank = 1.0
                // requirement: another comment comes between
                // like this one
                let comment = 1.0
                // requirement: this explains a function
                func f() {}
                // requirement: stays below the lid
                let formula = blank * 2
                // size: as in the datasheet
                var datasheet: Double = 3
                // size: 3 mm
                var three: Double = 3
                // size: 1...4 of these
                var names = ["a"]
                // toggle: for later
                var flag = true
                // color: the brand orange
                let brand = "#e8994a"
                // color: orange
                var named = theme.orange
                /// requirement: documentation
                let documented = 1.0
                let last = 1.0
                // Requirement: capitalised
                let capital = 1.0
            }
            // requirement: at the end
            """])
        #expect(scan.problems.isEmpty && scan.requirements.isEmpty && scan.colors.isEmpty)
        #expect(scan.marks.map(\.field) == ["flag"])  // a switch needs no comment
    }

    @Test func aShortRequirementCanBeCalledWall() {
        let scan = scanSizes(["Tube.swift": """
            struct Tube {
                // requirement: wall thickness
                let wall = 2.0
            }
            """])
        #expect(scan.requirements.first?.check == nil && scan.requirements.first?.label == "wall thickness")
    }

    @Test func numbersInALetAreConstants() {
        let scan = scanSizes(["Stand.swift": """
            import LetCAD
            let clearance = 0.2
            struct Stand: Solid {
                let side = 34.0
                let ribs = 6  // around the foot
                private let wallThickness: Double = 4, foot = -6.5, name = "a, b", lip = 1_000.5
                static let innerID: Int = 8
                // 34.0 ± 0.2
                let cell = 34.2
                // requirement
                let width = 25.0
                // code2cad: requirement Stand: Height

                let height = 95.0
                // size: 1...5
                var size: Double = 3
                var plain: Double = 3
                let formula = 2.0 * 3
                let range = 1...5, list = [1, 2], point = Point(1, 2)
                let color: Color = "#e8994a"
                let on = true
                // let commented = 1.0
                /*
                let blockComment = 1.0
                */
                let text = \"\"\"
                    let inText = 1.0
                    \"\"\"
                var body: some Solid {
                    let local = 2.0
                    Box(side) { let nested = 1.0 }
                }
                func f() {
                    let local = 2.0
                }
                struct Foot {
                    let depth = 3.0
                }
                let last = 1.0
            }
            extension Stand
            {
                static let brace = 2.0
            }
            """])
        #expect(scan.problems.isEmpty)
        #expect(scan.constants.map { "\($0.group): \($0.label) \(numberText($0.value))" } == [
            ": Clearance 0.2", "Stand: Side 34", "Stand: Ribs 6", "Stand: Wall thickness 4", "Stand: Foot -6.5", "Stand: Lip 1000.5", "Stand: Inner ID 8",
            "Stand: Cell 34.2", "Foot: Depth 3", "Stand: Last 1", "Stand: Brace 2",
        ])
        #expect(scan.requirements.map(\.field) == ["width", "height"] && scan.marks.map(\.field) == ["size"])
        #expect(scan.constants[1].line == 3 && Set(scan.constants.map(\.key)).count == scan.constants.count)
    }

    // what the 3D view tries to find what a constant changes
    @Test func constantsTakeANumberCloseToTheirs() {
        let code = "import LetCAD\nstruct Clip: Solid {\n    let wall = 3, foot: Double = 6.5  // mm\n}"
        let constants = scanSizes(["Clip.swift": code]).constants
        #expect(constants.map(\.field) == ["wall", "foot"])
        #expect(constants[0].nudged() == ["3.4500", "2.5500", "4", "2"])
        #expect(constants[0].setting("3.45", in: code) == code.replacingOccurrences(of: "wall = 3", with: "wall = 3.45"))
        #expect(constants[1].setting("6.9", in: code) == code.replacingOccurrences(of: "= 6.5", with: "= 6.9"))
        #expect(constants[0].setting("4", in: "import LetCAD") == nil)
        #expect(constants[0].place(in: code)?.old == "3")
    }

    @Test func aRequirementThatDrivesTheShapeIsANumberToChangeToo() {
        let code = "// requirement: wall(cup)\nlet thin = 1.0\n// requirement\nlet labelDepth = 0.6\nlet side = 34"
        let lets = scanSizes(["Needs.swift": code]).lets
        #expect(lets.map(\.key) == ["Needs.swift:5:side", "need:labelDepth"])
        #expect(lets[1].setting("0.7", in: code) == code.replacingOccurrences(of: "0.6", with: "0.7"))
    }

    @Test func bracesInTextAndCommentsDontEndAType() {
        let scan = scanSizes(["Text.swift": """
            struct Text
            {
                let a = "}", b = "\\"}"  // }
                /* } /* } */
                } */
                let c = \"\"\"
                    } struct Not {
                    \"\"\"
                func f() { if true { print("{") } }
                // requirement: Side
                let side = 1.0
            }
            """])
        #expect(scan.requirements.first?.owner == "Text")
    }

    @Test func withoutALabelTheNameIsTheLabel() {
        let scan = scanSizes(["Cube.swift": """
            struct Cube {
                //requirement
                let wallThickness = 2.0
                // requirement:
                let side: Double = 40
                // requirement: wall(cube)
                let thinnest_wall = 1.2
                // requirement: Mine
                let named = 1.0
                // size: 5...100
                var innerID: Double = 40
                // size: 3, 4, 6
                var m3Hole: Double = 4
                // toggle
                var roundedCorners: Double = 1
                // advanced: -0.5...0.5
                var slipFit: Double = 0.2
                // advanced: toggle
                var vent: Double = 0
                // color
                var accent = "#e8994a"
                // requirement
                let formula = side * 2
                // toggle
                var flag = true
                // size
                var plain: Double = 3
            }
            """])
        #expect(scan.problems.isEmpty)
        #expect(scan.requirements.map { "\($0.group): \($0.label)" } == ["Cube: Wall thickness", "Cube: Side", "Cube: Thinnest wall", "Cube: Mine"])
        #expect(scan.requirements[2].check == .wall && scan.requirements[2].parts == ["cube"])
        #expect(scan.marks.map(\.label) == ["Inner ID", "M3 hole", "Rounded corners", "Slip fit", "Vent", "Flag"])
        #expect(scan.marks.map(\.advanced) == [false, false, false, true, true, false])
        #expect(scan.marks[3].min == -0.5 && scan.marks[1].choices == [3, 4, 6])
        #expect(scan.colors.count == 1 && scan.colors[0].parts.isEmpty)
    }

    @Test func aRangeOrAListIsASliderWithoutAKeyword() {
        let scan = scanSizes(["Cube.swift": """
            struct Cube {
                // 0...15
                var edgeRounding: Double = 7.35
                //-10 ... 10 Lean, in degrees
                var lean: Double = 0
                // 3, 4, 6
                var hole: Double = 4
                // 2, 2.5, 3 Screw: Diameter
                var screw: Double = 3
                // size 5...100
                var side: Double = 40
                // advanced 0...0.5 Slip fit
                var fit: Double = 0.2
            }
            """])
        #expect(scan.problems.isEmpty)
        #expect(scan.marks.map { "\($0.group): \($0.label)" } == ["Cube: Edge rounding", "Cube: Lean, in degrees", "Cube: Hole", "Screw: Diameter", "Cube: Side", "Cube: Slip fit"])
        #expect(scan.marks[0].min == 0 && scan.marks[0].max == 15 && scan.marks[0].value == 7.35 && scan.marks[1].min == -10)
        #expect(scan.marks[2].choices == [3, 4, 6] && scan.marks[3].choices == [2, 2.5, 3])
        #expect(scan.marks.map(\.advanced) == [false, false, false, false, false, true])
    }

    @Test func aSizeNeedsNoType() {
        let code = """
            struct Cube {
                // 5...100
                var side = 34
                // 0...15
                public var rounding = 7.35  // mm
                // code2cad: toggle Cube: Open
                var open = 0
                // 0...15
                var formula = 3 * 2
                // 0...15
                var count: Int = 3
            }
            """
        let scan = scanSizes(["Cube.swift": "import Foundation\nimport Parts\n" + code])
        #expect(scan.problems.isEmpty)
        #expect(scan.marks.map(\.label) == ["Side", "Rounding", "Open", "Count"] && scan.marks.map(\.value) == [34, 7.35, 0, 3])
        #expect(scan.marks.map(\.isWhole) == [false, false, false, true])
        // without LetCAD Swift makes the whole ones Int, which only `: Int` asks for
        let plain = scanSizes(["Cube.swift": "import Kernel\n" + code])
        #expect(plain.marks.map(\.label) == ["Rounding", "Count"] && plain.problems.count == 1)
    }

    @Test func anIntMovesInWholeSteps() {
        let scan = scanSizes(["Bin.swift": """
            import LetCAD
            struct Bin: Solid {
                var rows: Int = 2      // 1...5
                var holes: Int = 4     // 2, 4, 6 Screws
                var columns: Int = 3.35  // 1...5
                var width: Double = 3  // 1...5
            }
            """])
        #expect(scan.problems.isEmpty)  // Swift says what is wrong with 3.35
        #expect(scan.marks.map(\.field) == ["rows", "holes", "width"] && scan.marks.map(\.isWhole) == [true, true, false])
        #expect(scan.marks[1].choices == [2, 4, 6])
        let halves = scanSizes(["Bin.swift": "struct Bin {\n    var rows: Int = 2  // 0.5...5\n    var holes: Int = 2  // 1, 2.5\n}"])
        #expect(halves.marks.isEmpty && halves.problems.count == 2)
    }

    @Test func commentsWithNumbersAreNotSliders() {
        let scan = scanSizes(["Prose.swift": """
            struct Plate {
                // 3 mm
                var one: Double = 3
                // 3, 4 or 5 mm
                var some: Double = 4
                // 3, 4, 5 and 6 are standard
                var more: Double = 4
                // 34.0 ± 0.2
                var cell: Double = 34.2
                // 0...15
                var computed: Double { 3 }
                // 0...15
                let fixed: Double = 3
                // 0...15

                var blank: Double = 3
                // size of the plate
                var plate: Double = 3
            }
            """])
        #expect(scan.problems.isEmpty && scan.marks.isEmpty)
    }

    @Test func aShortTagCanEndTheLine() {
        let scan = scanSizes(["Cube.swift": """
            import LetCAD
            struct Cube {
                var edgeRounding: Double = 4    // 2...8
                var next: Double = 3
                var side = 34 // 5...100 Width
                var hole: Double = 4  // 3, 4, 6 Screw: Diameter
                var label: Double = 1 // toggle
                var fit: Double = 0.2 // advanced: 0...0.5 Slip fit
                let wall = 1.2 // requirement: wall(cube) Print: Thinnest wall
                let depth = 8.0 // requirement
                var accent = "#e8994a" // color: lid, lid_*
                var color: Color = "#5b8ec4" // color
            }
            """])
        #expect(scan.problems.isEmpty)
        #expect(scan.marks.map { "\($0.field) \($0.group): \($0.label)" } == ["edgeRounding Cube: Edge rounding", "side Cube: Width", "hole Screw: Diameter", "label Cube: Label", "fit Cube: Slip fit"])
        #expect(scan.marks[0].min == 2 && scan.marks[0].max == 8 && scan.marks[0].value == 4 && scan.marks[0].line == 2)
        #expect(scan.marks.map(\.advanced) == [false, false, false, false, true])
        #expect(scan.requirements.map { "\($0.group): \($0.label)" } == ["Print: Thinnest wall", "Cube: Depth"])
        #expect(scan.colors.map(\.parts) == [["lid", "lid_*"], []])
        #expect(scan.constants.isEmpty)
    }

    @Test func aTrueOrFalseIsASwitch() {
        let scan = scanSizes(["Cube.swift": """
            import LetCAD
            struct Cube: Solid {
                var round = true
                public var open: Bool = false  // both ends
                // toggle: Rounded corners
                var corners = true
                // advanced: Vent hole
                var vent = false
                var slot = true // advanced
                // advanced users only
                var ribs = true
                var old = 0 // toggle
                private var debug = true
                let fixed = true
                static var shared = true
                var both = true && false
                var computed: Bool { true }
                // 0...1
                var ranged = true
                var body: some Solid {
                    var inside = true
                    Box(1)
                }
            }
            var loose = true
            """])
        #expect(scan.problems.isEmpty && scan.constants.isEmpty)
        #expect(scan.marks.map { "\($0.field): \($0.label)" } == ["round: Round", "open: Open", "corners: Rounded corners", "vent: Vent hole", "slot: Slot", "ribs: Ribs", "old: Old", "ranged: Ranged"])
        #expect(scan.marks.allSatisfy { $0.toggle && $0.min == 0 && $0.max == 1 && $0.group == "Cube" })
        #expect(scan.marks.map(\.value) == [1, 0, 1, 0, 1, 1, 0, 1])
        #expect(scan.marks.map(\.advanced) == [false, false, false, true, true, false, false, false])
        #expect(scan.marks.filter { !$0.isBool }.map(\.field) == ["old"])
        #expect(scanSizes(["A.swift": "struct A {\n    // code2cad: toggle Lid: Open\n    var open = true\n}"]).marks.map { "\($0.group): \($0.label)" } == ["Lid: Open"])
        #expect(scanSizes(["A.swift": "struct A {\n    // code2cad: 0...5 Open\n    var open = true\n}"]).problems.count == 1)
    }

    @Test func theTagAboveWinsOverTheOneAtTheEnd() {
        let scan = scanSizes(["Cube.swift": """
            struct Cube {
                // 0...15 Above
                var both: Double = 4 // 2...8 End
                // code2cad: 1...5 Cube: Long
                var long: Double = 4 // 2...8 End
                // just a remark
                var remark: Double = 4 // 2...8 End
            }
            """])
        #expect(scan.problems.isEmpty)
        #expect(scan.marks.map(\.label) == ["Above", "Long", "End"])
        #expect(scan.marks.map(\.max) == [15, 5, 8])
    }

    @Test func otherCommentsAtTheEndAreNotTags() {
        let scan = scanSizes(["Cube.swift": """
            struct Cube {
                var cell: Double = 34.2  // 34.0 ± 0.2
                var some: Double = 4  // 3, 4 or 5 mm
                var link = "https://a.b // 2...8"
                var twice: Double { 4 }  // 2...8
                func f() {
                    var inside: Double = 4  // 2...8
                }
            }
            """])
        #expect(scan.problems.isEmpty && scan.marks.isEmpty)
    }

    @Test func aSliderWritesOnlyTheNumberBeforeItsRange() throws {
        let line = "    var edgeRounding: Double = 4    // 2...8"
        let texts = ["Cube.swift": "struct Cube {\n\(line)\n}"]
        let mark = try #require(scanSizes(texts).marks.first)
        let places = SizePlaces.find(texts: texts, sizes: [(key: mark.key, owner: mark.owner, field: mark.field)],
                                     hunks: ["Cube.swift": [GitHunk(at: 1, count: 1, old: ["    var edgeRounding: Double = 3    // 2...8"])]])
        #expect(places["edgeRounding"]?.committed == 3)  // what Reset goes back to
        let edit = try #require(SizePlaces.unsaved(values: ["edgeRounding": 6.5], standard: ["edgeRounding": 4], places: places).first)
        #expect(edit.old == "4" && edit.new == "6.5" && edit.line == 1)
        let start = line.utf16.index(line.startIndex, offsetBy: edit.column)
        #expect(line.replacingCharacters(in: start..<line.index(start, offsetBy: edit.old.count), with: edit.new) == "    var edgeRounding: Double = 6.5    // 2...8")
    }

    // Examples/cube at its shortest: no types, no tags, one slider
    @Test func theSimplestModelHasItsColorConstantAndSlider() {
        let scan = scanSizes(["Cube.swift": """
            import LetCAD

            struct Cube: Solid {
                
                let color = "#f2b500"
                let side = 60 
                
                // 2...20
                var edgeRounding = 8.0

                var body: some Solid {
                    Box(side)
                    .fillet(edgeRounding)
                }
            }
            """])
        #expect(scan.problems.isEmpty)
        #expect(scan.colors.map(\.key) == ["Cube.color"])
        #expect(scan.colors.map(\.value) == ["#f2b500"])
        #expect(scan.constants.map(\.label) == ["Side"])
        #expect(scan.marks.map(\.label) == ["Edge rounding"])
    }
}
