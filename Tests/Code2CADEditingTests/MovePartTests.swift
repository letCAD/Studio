import Code2CADCore
import Foundation
import Testing
@testable import Code2CADEditing

@Suite struct MovePartTests {
    // the line in the body of the assembly shown, among structs for each part
    private func ask(_ body: String, _ part: String, by: [Double]? = nil, parts: [(String, String?)] = [("cup", "Cup"), ("cap", "Cap")], more: String = "") -> MoveAnswer {
        let code = "import LetCAD\n\nstruct Case: Assembly {\n    let wall = 2\n    var cup = Cup()\n\n    var body: some Assembly {\n\(body)\n    }\n}\n\(more)\n"
            + "struct Cup: Solid { var body: some Solid { Box(3) } }\nstruct Cap: Solid { var body: some Solid { Box(4) } }\n"
        return movePart(MoveRequest(DeleteRequest(part: part, module: "box", parts: parts.map { .init(name: $0.0, owner: $0.1) }, printed: parts.map(\.0), code: [.init(path: "Case.swift", text: code)], config: .init(path: "code2cad.json", text: "{ \"model\": \"Case\" }"), tests: nil), by: by))
    }

    private func after(_ body: String, _ part: String, by: [Double], parts: [(String, String?)] = [("cup", "Cup"), ("cap", "Cap")], more: String = "") -> String {
        let answer = ask(body, part, by: by, parts: parts, more: more)
        guard let edit = answer.moved?.edits.first else { return answer.problem ?? "?" }
        let whole = "import LetCAD\n\nstruct Case: Assembly {\n    let wall = 2\n    var cup = Cup()\n\n    var body: some Assembly {\n\(body)\n    }\n}\n\(more)\n"
            + "struct Cup: Solid { var body: some Solid { Box(3) } }\nstruct Cap: Solid { var body: some Solid { Box(4) } }\n"
        let done = edit.applied(to: whole)!
        #expect(edit.reversed.applied(to: done) == whole)
        let from = done.range(of: "var body: some Assembly {\n")!.upperBound
        return more.isEmpty ? String(done[from..<done.range(of: "\n    }\n}\n", range: from..<done.endIndex)!.lowerBound]) : done
    }

    @Test func theNumberOfItsOffsetFollows() {
        for (line, by, new) in [
            ("Cap()", [5.0, 0, 0], "Cap().offset(x: 5)"),
            ("Cap()", [5, -2.5, 0], "Cap().offset(x: 5, y: -2.5)"),
            ("Cap().offset(x: 20)", [5, 0, 0], "Cap().offset(x: 25)"),
            ("Cap().offset(x: 20)", [0, 0, 3], "Cap().offset(x: 20, z: 3)"),
            ("Cap().offset(z: 3)", [1, 0, 0], "Cap().offset(x: 1, z: 3)"),
            ("Cap().offset(x: 20, z: 3)", [-20, 0, 0], "Cap().offset(z: 3)"),
            ("Cap().offset(x: 20)", [-20, 0, 0], "Cap()"),
            ("Cap().offset(x: -3)", [1.25, 0, 0], "Cap().offset(x: -1.75)"),
            ("Cap().offset(x: 0.1)", [0.2, 0, 0], "Cap().offset(x: 0.3)"),
            ("Cap().offset(z: wall)", [0, 0, 5], "Cap().offset(z: wall + 5)"),
            ("Cap().offset(z: wall + 5)", [0, 0, -5], "Cap().offset(z: wall)"),
            ("Cap().offset(z: 2 * wall + 5)", [0, 0, -7.5], "Cap().offset(z: 2 * wall - 2.5)"),
            ("Cap().offset(z: 3 * 2)", [0, 0, 1], "Cap().offset(z: 3 * 2 + 1)"),
            ("Cap().offset(z: -wall)", [0, 0, 1], "Cap().offset(z: -wall + 1)"),
            ("Cap().offset(z: wall > 1 ? 5 : 3)", [0, 0, 1], "Cap().offset(z: (wall > 1 ? 5 : 3) + 1)"),
            ("Cap().offset(z: max(wall, 3))", [0, 0, 1], "Cap().offset(z: max(wall, 3) + 1)"),
            ("Cap().up(5)", [0, 0, 2], "Cap().up(7)"),
            ("Cap().up(5)", [0, 0, -7], "Cap().down(2)"),
            ("Cap().down(5)", [0, 0, 2], "Cap().down(3)"),
            ("Cap().down(wall)", [0, 0, 2], "Cap().down(wall - 2)"),
            ("Cap().up(5)", [1, 0, 0], "Cap().up(5).offset(x: 1)"),
            ("Cap().rotated(90)", [1, 0, 0], "Cap().rotated(90).offset(x: 1)"),
            ("Cap().offset(x: 4).rotated(90)", [1, 0, 0], "Cap().offset(x: 4).rotated(90).offset(x: 1)"),
            ("Cap().offset(x: 4).ghost().color(\"#919191\")", [1, 0, 0], "Cap().offset(x: 5).ghost().color(\"#919191\")"),
            ("Cap().ghost()  // bought", [1, 0, 0], "Cap().offset(x: 1).ghost()  // bought"),
        ] { #expect(after("        Cup()\n        \(line)", "cap", by: by) == "        Cup()\n        \(new)") }
    }

    // what Duplicate, Mirror and Repeat write (CopyPart)
    @Test func aCopyMovesOnItsOwn() {
        let caps: [(String, String?)] = [("cup", "Cup"), ("cap", "Cap"), ("cap-2", "Cap")], two = "        Cup()\n        Cap()\n        Cap().offset(x: 20)"
        #expect(after(two, "cap-2", by: [5, 0, 1], parts: caps) == "        Cup()\n        Cap()\n        Cap().offset(x: 25, z: 1)")
        #expect(after(two, "cap", by: [5, 0, 0], parts: caps) == "        Cup()\n        Cap().offset(x: 5)\n        Cap().offset(x: 20)")
        #expect(after("        Cup()\n        Cap()\n        Cap().mirrored(.x)", "cap-2", by: [5, 0, 0], parts: caps) == "        Cup()\n        Cap()\n        Cap().mirrored(.x).offset(x: 5)")
        #expect(ask("        Cup()\n        Cap().at(Pattern.row(2, spacing: 9))", "cap-2", parts: caps).problem == "A pattern places it with its copies. Move them in the code")
    }

    @Test func aModifierALine() {
        #expect(after("        Cap()\n            .rotated(90)\n            .ghost()", "cap", by: [0, 0, 1]) == "        Cap()\n            .rotated(90)\n            .offset(z: 1)\n            .ghost()")
        #expect(after("        Cap()\n            .offset(z: 1)\n            .ghost()", "cap", by: [0, 0, -1]) == "        Cap()\n            .ghost()")
        #expect(ask("        Cap()\n            .rotated(90)", "cap", by: [0, 0, 1]).moved?.place == .init(file: "Case.swift", line: 10))
        #expect(ask("        Cap()\n            .offset(z: 1)", "cap", by: [0, 0, 1]).moved?.place.line == 9)
    }

    @Test func findsTheLineOfOne() {
        #expect(after("        cup\n        Cap()", "cup", by: [1, 0, 0]) == "        cup.offset(x: 1)\n        Cap()")
        #expect(after("        let lid = Cap()\n\n        lid", "cap", by: [1, 0, 0]) == "        let lid = Cap()\n\n        lid.offset(x: 1)")
        let two: [(String, String?)] = [("cap", "Cap"), ("cap-2", "Cap"), ("lid", "Cap")]
        #expect(after("        Cap()\n        Cap().part(\"lid\")\n        Cap()", "cap-2", by: [1, 0, 0], parts: two) == "        Cap()\n        Cap().part(\"lid\")\n        Cap().offset(x: 1)")
        #expect(after("        Cap()\n        Cap().part(\"lid\")\n        Cap()", "lid", by: [1, 0, 0], parts: two) == "        Cap()\n        Cap().offset(x: 1).part(\"lid\")\n        Cap()")
        // one that is only shown gets the plain name
        #expect(after("        Cap()\n        Cap().ghost()", "cap", by: [1, 0, 0], parts: [("cap-2", "Cap"), ("cap", "Cap")]) == "        Cap()\n        Cap().offset(x: 1).ghost()")
        #expect(after("        Cap()\n        Cap().ghost()", "cap-2", by: [1, 0, 0], parts: [("cap-2", "Cap"), ("cap", "Cap")]) == "        Cap().offset(x: 1)\n        Cap().ghost()")
        // a part of letCAD's own, of no struct of the model
        #expect(after("        Bearing(.b608)", "bearing", by: [1, 0, 0], parts: [("bearing", "Bearing")]) == "        Bearing(.b608).offset(x: 1)")
    }

    @Test func whatIsInsideMovesAlong() {
        let tray = "struct Tray: Solid {\n    @PartsBuilder var content: Parts\n    var body: some Solid {\n        Box(9)\n        content.offset(z: 2)\n    }\n}"
        let parts: [(String, String?)] = [("tray", "Tray"), ("cap", "Cap"), ("cup", "Cup")]
        let body = "        Tray {\n            Cap().offset(z: wall + 1)\n        }\n        Cup()"
        #expect(ask(body, "tray", parts: parts, more: tray).look == .init(at: [0, 0, 0], with: ["cap"]))
        #expect(ask(body, "cap", parts: parts, more: tray).look == .init(at: [0, 0, 1], with: []))
        #expect(after(body, "tray", by: [4, 0, 0], parts: parts, more: tray).contains("        }.offset(x: 4)\n        Cup()"))
        #expect(ask(body, "cap", parts: parts, more: tray.replacing(".offset(z: 2)", with: ".offset(z: 2).rotated(90)")).problem?.contains("turns") == true)
        #expect(ask(body.replacing("}\n", with: "}.rotated(90)\n"), "cap", parts: parts, more: tray).problem?.contains("turned") == true)
    }

    @Test func anAssemblyInAnother() {
        let pair = "struct Pair: Assembly {\n    var body: some Assembly {\n        Cap().offset(x: 3)\n    }\n}"
        let parts: [(String, String?)] = [("cup", "Cup"), ("cap", "Cap")]
        #expect(after("        Cup()\n        Pair().offset(z: 9)", "cap", by: [1, 0, 0], parts: parts, more: pair).contains("        Cap().offset(x: 4)\n"))
        #expect(ask("        Cup()\n        Pair().rotated(9)", "cap", parts: parts, more: pair).problem?.contains("turned") == true)
        #expect(ask("        Pair()\n        Pair()", "cap", parts: parts, more: pair).problem?.contains("more than once") == true)
    }

    @Test func refusedWhenItIsUnclear() {
        for (body, says) in [
            ("for i in 0..<2 { Cap().offset(x: i * 5) }", "loop"),
            ("if wall > 1 { Cap() } else { Cap().offset(x: 1) }", "which line"),
            ("Cup()", "no line"),
            ("Cap().offset(x: 1 /* mm */)", "comment"),
        ] { #expect(ask("        \(body)", "cap", by: [1, 0, 0]).problem?.contains(says) == true, "\(body): \(ask("        \(body)", "cap", by: [1, 0, 0]))") }
        #expect(ask("        Cap()", "cap", by: [0, 0, 0]).problem != nil)
        #expect(ask("        Cap()", "cap", by: [.nan, 0, 0]).problem != nil)
        #expect(ask("        Cap()", "gone", by: [1, 0, 0]).problem != nil)
    }
}
