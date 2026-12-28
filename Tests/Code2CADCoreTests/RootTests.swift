@testable import Code2CADCore
import Foundation
import Testing

private let cube = "import LetCAD\n\nstruct Cube: Solid {\n    let gap = 1\n    var side = 80     // 10...80\n    var body: some Solid { Box(side) }\n}\n"
private let assembly = "import LetCAD\n\nstruct CubeInBox: Assembly {\n    var body: some Assembly { Cube() }\n}\n"

@Suite struct RootTests {
    @Test func aModelOfSolidsNeedsNoModel() throws {
        #expect(try ModelRoot.find(in: ["Cube.swift": cube]) == .solid("Cube"))
        #expect(try ModelRoot.find(in: ["Cube.swift": cube, "Assembly.swift": assembly]) == .solid("CubeInBox"))
        #expect(try ModelRoot.find(in: ["Cube.swift": cube, "Assembly.swift": assembly], named: "Cube") == .solid("Cube"))
        // commented out, or private to another
        let lid = "import LetCAD\nprivate struct Pin: Solid {}\n/* struct Hinge: Solid {} */\n// struct Lid: Solid {}\n"
        #expect(try ModelRoot.find(in: ["Cube.swift": cube, "Lid.swift": lid]) == .solid("Cube"))
        #expect(try ModelRoot.find(in: ["Empty.swift": "import LetCAD\n"]) == nil)
        #expect(try ModelRoot.find(in: ["Other.swift": "struct Cube: Solid {}\n"]) == nil)
    }

    @Test func modelsWithABuildStayAsTheyWere() throws {
        let model = "struct Model {\n    var cube = Cube()\n}\n", build = "struct Assembly {}\nextension Model { func build(draft: Bool) throws -> Assembly { Assembly() } }\n"
        #expect(try ModelRoot.find(in: ["Cube.swift": cube, "Model.swift": model, "Build.swift": build]) == .model("Model"))
        #expect(try ModelRoot.find(in: ["Cube.swift": cube, "Model.swift": "import LetCAD\nstruct Model: Solid {}\n", "Build.swift": build]) == .model("Model"))
        #expect(try ModelRoot.find(in: ["Case.swift": "struct Case {}"], named: "Case") == .model("Case"))
    }

    @Test func whatCantBeToldIsSaid() {
        #expect { try ModelRoot.find(in: ["A.swift": cube, "B.swift": cube.replacing("Cube", with: "Lid")]) } throws: { "\($0)".contains("Cube, Lid") && "\($0)".contains("Assembly.swift") }
        #expect { try ModelRoot.find(in: ["A.swift": assembly, "B.swift": assembly.replacing("CubeInBox", with: "Desk")]) } throws: { "\($0)".contains("Several assemblies") }
        #expect { try ModelRoot.find(in: ["A.swift": cube], named: "Box") } throws: { "\($0)".contains("Box") }
    }

    @Test func sizesAreAskedForWhereTheyAreWritten() throws {
        let marks = scanSizes(["Cube.swift": cube]).marks
        let asking = SizeAsking(marks, in: ["Cube.swift": cube])
        #expect(asking.texts["Cube.swift"] == cube.replacing("side = 80 ", with: "side = code2cadSize(0, 80) "))
        #expect(asking.answers.contains("case 0: return 80"))
        // over the live program's numbers
        let live = LiveCode(["Cube.swift": cube]).asking()
        let both = try #require(SizeAsking(marks, in: live).texts["Cube.swift"])
        #expect(both.contains(/side = code2cadSize\(0, code2cadWhole\(\d+, 80\)\)/))
        #expect(both.contains(/let gap = code2cadWhole\(\d+, 1\)/))
        #expect(both.components(separatedBy: "\n").count == cube.components(separatedBy: "\n").count)
    }

    @Test func switchesAreAskedForToo() throws {
        let code = cube.replacing("    var side = 80 ", with: "    var round = true\n    var side = 80 ")
        let marks = scanSizes(["Cube.swift": code]).marks
        let asking = SizeAsking(marks, in: ["Cube.swift": code])
        #expect(asking.texts["Cube.swift"]?.contains("var round = code2cadSwitch(0, true)") == true)
        #expect(asking.answers.contains("case 0: return true ? 1 : 0"))
        let both = try #require(SizeAsking(marks, in: LiveCode(["Cube.swift": code]).asking()).texts["Cube.swift"])
        #expect(both.contains(/var round = code2cadSwitch\(0, code2cadFlag\(\d+, true\)\)/))
    }

    @Test func countsAreAskedForAsInt() throws {
        let code = cube.replacing("var side = 80 ", with: "var side: Int = 80 ")
        let marks = scanSizes(["Cube.swift": code]).marks
        #expect(SizeAsking(marks, in: ["Cube.swift": code]).texts["Cube.swift"]?.contains("var side: Int = code2cadCount(0, 80)") == true)
        let both = try #require(SizeAsking(marks, in: LiveCode(["Cube.swift": code]).asking()).texts["Cube.swift"])
        #expect(both.contains(/side: Int = code2cadCount\(0, code2cadWhole\(\d+, 80\)\)/))
    }

    @Test func theFileOfEachStruct() {
        #expect(ModelRoot.files(of: ["Cube.swift": cube, "Assembly.swift": assembly]) == ["Cube": "Cube.swift", "CubeInBox": "Assembly.swift"])
    }
}
