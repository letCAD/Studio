import Code2CADCore
import Foundation
import Testing
@testable import Code2CADEditing

@Suite struct CopyPartTests {
    private let post = "import LetCAD\n\nstruct Post: Solid {\n    var body: some Solid { Cylinder(d: 6, h: 10) }\n}\n"
    private let plate = "import LetCAD\n\nstruct Plate: Solid {\n    var body: some Solid { Box(60, 40, 2) }\n}\n"
    private let package = "        .product(name: \"LetCAD\", package: \"letCAD\")\n"
    private func assembly(_ lines: String...) -> String {
        "import LetCAD\n\nstruct Stand: Assembly {\n    let width = 60\n    let depth = 40\n    var lid = Plate()\n\n    var body: some Assembly {\n\(lines.map { "        \($0)\n" }.joined())    }\n}\n"
    }

    private func ask(_ way: CopyRequest.Way, _ part: String = "post", in code: [String: String], parts: [String: String] = ["plate": "Plate", "post": "Post"], ghosts: Set<String> = [], hasParts: Bool = true) -> CopyAnswer {
        copyPart(CopyRequest(way, model: model(part, code, parts, ghosts), package: .init(path: "Package.swift", text: package), hasParts: hasParts, taken: ["Box"]))
    }
    private func model(_ part: String, _ code: [String: String], _ parts: [String: String], _ ghosts: Set<String> = []) -> DeleteRequest {
        DeleteRequest(part: part, module: "stand", parts: parts.sorted { $0.key < $1.key }.map { .init(name: $0.key, owner: $0.value) }, printed: parts.keys.filter { !ghosts.contains($0) },
                      code: code.sorted { $0.key < $1.key }.map { .init(path: $0.key, text: $0.value) }, config: nil, tests: nil)
    }
    // the assembly's lines after it, and that they are the same bytes when it's undone
    private func lines(_ way: CopyRequest.Way, _ part: String = "post", _ lines: String..., parts: [String: String] = ["plate": "Plate", "post": "Post"], ghosts: Set<String> = []) throws -> String {
        let before = assembly("Plate()").replacing("        Plate()\n", with: lines.map { "        \($0)\n" }.joined())
        let answer = ask(way, part, in: ["Assembly.swift": before, "Post.swift": post, "Plate.swift": plate], parts: parts, ghosts: ghosts)
        let made = try #require(answer.made, "\(answer.problem ?? "")"), edit = try #require(made.edits.first)
        let after = try #require(edit.applied(to: before))
        #expect(made.edits.count == 1 && edit.reversed.applied(to: after) == before)
        let all = after.components(separatedBy: "\n")
        #expect(all[made.place.line - 1].contains("Post") || all[made.place.line - 1].contains("lid") || all[made.place.line - 1].contains(".at("), "\(all[made.place.line - 1])")
        return after.components(separatedBy: "some Assembly {\n")[1].components(separatedBy: "\n    }\n}")[0].replacing("        ", with: "")
    }

    @Test func aSecondLineBesideIt() throws {
        #expect(try lines(.duplicate(by: 20), "post", "Post()  // one", "Plate()") == "Post()  // one\nPost().offset(x: 20)\nPlate()")
        #expect(try lines(.duplicate(by: 20), "post", "Post().offset(x: -5, z: 2)", "Plate()") == "Post().offset(x: -5, z: 2)\nPost().offset(x: 15, z: 2)\nPlate()")
        #expect(try lines(.duplicate(by: 20), "post", "Post().offset(z: 2).color(\"#ffffff\")", "Plate()") == "Post().offset(z: 2).color(\"#ffffff\")\nPost().offset(x: 20, z: 2).color(\"#ffffff\")\nPlate()")
        #expect(try lines(.duplicate(by: 20), "post", "Post().offset(x: width / 2)", "Plate()").contains(".offset(x: width / 2 + 20)"))
        #expect(try lines(.duplicate(by: 20), "post", "Post().offset(x: width / 2 - 8, z: 2)", "Plate()").contains(".offset(x: width / 2 + 12, z: 2)"))
        #expect(try lines(.duplicate(by: 20), "plate", "Post(); lid; Post()", parts: ["plate": "Plate", "post": "Post", "post-2": "Post"]) == "Post(); lid; lid.offset(x: 20); Post()")
        // its own name isn't given twice
        #expect(try lines(.duplicate(by: 20), "post", "Post().ghost()", "Plate()", ghosts: ["post"]) == "Post().ghost()\nPost().offset(x: 20).ghost(\"post-2\")\nPlate()")
        #expect(try lines(.duplicate(by: 20), "leg", "Post().part(\"leg\")", "Plate()", parts: ["leg": "Post", "plate": "Plate"]).contains("Post().offset(x: 20).part(\"leg-2\")"))
    }

    @Test func theOneThatWasClicked() throws {
        let three = ["plate": "Plate", "post": "Post", "post-2": "Post"]
        let answer = ask(.duplicate(by: 9), "post", in: ["Assembly.swift": assembly("Post()", "Plate()", "Post().offset(y: 7)"), "Post.swift": post, "Plate.swift": plate], parts: three)
        #expect(answer.made?.part == "post-3")
        #expect(try lines(.duplicate(by: 9), "post-2", "Post()", "Plate()", "Post().offset(y: 7)", parts: three) == "Post()\nPlate()\nPost().offset(y: 7)\nPost().offset(x: 9, y: 7)")
        #expect(try lines(.duplicate(by: 9), "post", "Post()", "Plate()", "Post().offset(y: 7)", parts: three) == "Post()\nPlate()\nPost().offset(y: 7)\nPost().offset(x: 9)")
        // only that one is deleted
        let code = ["Assembly.swift": assembly("Post()", "Plate()", "Post().offset(y: 7)"), "Post.swift": post, "Plate.swift": plate]
        let deleted = try #require(deletePart(model("post-2", code, three)).deleted)
        #expect(deleted.parts == ["post-2"] && deleted.files.isEmpty && deleted.edits.count == 1 && deleted.edits[0].applied(to: code["Assembly.swift"]!) == assembly("Post()", "Plate()"))
    }

    // also when there is nothing else, and for one that comes from a library
    @Test func oneOfTwoIsDeleted() throws {
        let code = ["Assembly.swift": assembly("Post()", "Post().offset(x: 9)", "Nut().ghost()", "Nut().up(3).ghost(\"nut-2\")"), "Post.swift": post, "Plate.swift": plate]
        let parts = ["post": "Post", "post-2": "Post", "nut": "Nut", "nut-2": "Nut"]
        for (part, line) in [("post", "        Post()\n"), ("nut-2", "        Nut().up(3).ghost(\"nut-2\")\n")] {
            let deleted = try #require(deletePart(model(part, code, parts, ["nut", "nut-2"])).deleted)
            #expect(deleted.edits[0].applied(to: code["Assembly.swift"]!) == code["Assembly.swift"]!.replacing(line, with: ""))
        }
    }

    // a pattern's are one line, so they go together, and the answer says so
    @Test func allOfAPatternAreDeleted() throws {
        let code = ["Assembly.swift": assembly("Plate()", "Post().at(Pattern.corners(20, 30))"), "Post.swift": post, "Plate.swift": plate]
        let deleted = try #require(deletePart(model("post-3", code, ["plate": "Plate", "post": "Post", "post-2": "Post", "post-3": "Post", "post-4": "Post"])).deleted)
        #expect(deleted.parts == ["post", "post-2", "post-3", "post-4"])
    }

    @Test func mirrored() throws {
        #expect(try lines(.mirror(axis: .x), "post", "Post().offset(x: 20)", "Plate()") == "Post().offset(x: 20)\nPost().offset(x: 20).mirrored(.x)\nPlate()")
        #expect(try lines(.mirror(axis: .y), "post", "Post()\n            .offset(y: 20)\n            .color(\"#ffffff\")", "Plate()").contains("Post()\n    .offset(y: 20)\n    .mirrored(.y)\n    .color(\"#ffffff\")"))
    }

    @Test func repeated() throws {
        #expect(try lines(.corners(width: "40", depth: "30"), "post", "Post().offset(x: 20, y: -15, z: 2)", "Plate()") == "Post().offset(z: 2).at(Pattern.corners(40, 30))\nPlate()")
        #expect(try lines(.corners(width: "width - 10", depth: "30"), "post", "Post()\n            .offset(x: 20, y: 15)", "Plate()") == "Post()\n    .at(Pattern.corners(width - 10, 30))\nPlate()")
        #expect(try lines(.row(count: "3", spacing: "12.5", axis: .x), "post", "Post().offset(y: 4)", "Plate()") == "Post().offset(y: 4).at(Pattern.row(3, spacing: 12.5))\nPlate()")
        #expect(try lines(.row(count: "3", spacing: "12", axis: .y), "post", "Post()  // legs", "Plate()") == "Post().at(Pattern.row(3, spacing: 12, along: .y))  // legs\nPlate()")
        #expect(try lines(.around(count: "6"), "post", "Post().offset(x: 20).color(\"#ffffff\")", "Plate()") == "Post().offset(x: 20).color(\"#ffffff\").repeated(6)\nPlate()")
        // a reference stays one part
        #expect(try lines(.corners(width: "40", depth: "30"), "post", "Post().ghost()", "Plate()", ghosts: ["post"]) == "Post().at(Pattern.corners(40, 30)).ghost()\nPlate()")
    }

    @Test func whereItsCornersAre() {
        func look(_ line: String) -> CopyAnswer.Look? { ask(.look, in: ["Assembly.swift": assembly(line, "Plate()"), "Post.swift": post, "Plate.swift": plate]).look }
        #expect(look("Post().offset(x: -20, y: 12.5, z: 3)") == .init(width: "40", depth: "25"))
        #expect(look("Post().offset(x: width / 2 - 5, y: -depth / 2 + 5).up(3)") == .init(width: "width - 10", depth: "depth - 10"))
        #expect(look("Post().offset(x: (width - 8) / 2, y: lid.size + 3 * width)") == .init(width: "width - 8", depth: "2 * lid.size + 6 * width"))
        #expect(look("Post().offset(x: 20).rotated(90)") == .init())
        #expect(look("Post()") == .init())
    }

    @Test func partsIsLinkedForAPattern() throws {
        let code = ["Assembly.swift": assembly("Post()", "Plate()"), "Post.swift": post, "Plate.swift": plate]
        let edits = try #require(ask(.corners(width: "40", depth: "30"), in: code, hasParts: false).made).edits
        #expect(edits.map(\.file) == ["Assembly.swift", "Package.swift"])
        #expect(edits[0].applied(to: code["Assembly.swift"]!)?.hasPrefix("import Parts\n") == true)
        #expect(edits[1].applied(to: package)?.contains("Parts") == true)
        #expect(ask(.around(count: "6"), in: code, hasParts: false).made?.edits.count == 1)
    }

    @Test func aModelOfOneSolid() throws {
        let code = ["Post.swift": post], own = ["post": "Post"]
        let two = try #require(ask(.duplicate(by: 20), in: code, parts: own).made)
        #expect(two.edits[0].applied(to: "") == "import LetCAD\n\nstruct Posts: Assembly {\n    var body: some Assembly {\n        Post()\n        Post().offset(x: 20)\n    }\n}\n")
        #expect(two.part == "post-2" && two.place == .init(file: "Assembly.swift", line: 6))
        let four = try #require(ask(.corners(width: "40", depth: "30"), in: code, parts: own, hasParts: false).made)
        #expect(four.edits[0].applied(to: "")?.contains("import Parts\n") == true && four.edits[0].applied(to: "")?.contains("        Post().at(Pattern.corners(40, 30))\n") == true)
    }

    @Test func refused() {
        func problem(_ way: CopyRequest.Way, _ lines: String, parts: [String: String] = ["plate": "Plate", "post": "Post"]) -> String {
            ask(way, in: ["Assembly.swift": assembly(lines, "Plate()"), "Post.swift": post, "Plate.swift": plate], parts: parts).problem ?? "none"
        }
        #expect(problem(.duplicate(by: 9), "Post().at(Pattern.corners(4, 3))", parts: ["post": "Post", "post-2": "Post"]).contains("repeated already"))
        #expect(problem(.duplicate(by: 9), "Group { Post() }").contains("inside Group"))
        #expect(problem(.duplicate(by: 9), "for i in 0..<3 { Post().offset(x: i * 9) }").contains("loop"))
        #expect(problem(.duplicate(by: 9), "if width > 3 { Post() } else { Post().offset(x: 3) }").contains("several places"))
        #expect(problem(.around(count: "3"), "Post().part(\"post\")").contains("same name"))
        #expect(problem(.around(count: "1"), "Post()").contains("whole number"))
        for size in ["", "0", "-3", "4 4", "wide", "3 // no", "4) + (3", "a ? 1 : 2"] { #expect(problem(.corners(width: size, depth: "3"), "Post()") != "none", "\(size)") }
    }
}
