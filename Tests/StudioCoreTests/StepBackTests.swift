import Foundation
import Testing
@testable import StudioCore

@Suite struct StepBackTests {
    private func file(_ body: String, more: String = "", end: String = "\n") -> String {
        "import LetCAD\n\nstruct Cup: Solid {\n    var wall = 2  // 1...5\n\n    var body: some Solid {\n\(body)\n    }\n\(more)}\n".replacing("\n", with: end)
    }
    private func blanked(_ text: String, _ step: Int) throws -> String { try #require(StepBack.blanked(["Cup.swift": text], "Cup", after: step)).text }
    private func squeezed(_ text: String) -> String { text.replacing(/\s+/, with: " ") }
    private func body(_ text: String) -> String { squeezed(text).firstMatch(of: /some Solid \{ (.*?) \} \}/).map { String($0.1) } ?? squeezed(text) }

    // MARK: - the code at a step

    @Test func laterStepsGo() throws {
        let text = file("        Box(20)  // é 👍\n            .fillet(3)\n            .hollow(wall: wall)")
        #expect(body(try blanked(text, 0)) == "Box(20)")
        #expect(body(try blanked(text, 1)) == "Box(20) // é 👍 .fillet(3)")
        #expect(try blanked(text, 2) == text)
        for step in 0..<3 {
            let now = try blanked(text, step)
            #expect(now.utf16.count == text.utf16.count && now.split(separator: "\n", omittingEmptySubsequences: false).count == text.split(separator: "\n", omittingEmptySubsequences: false).count)
        }
    }

    @Test func laterSolidsGoToo() throws {
        let text = file("        let r = 3\n        Box(20)\n            .fillet(r)\n        Cylinder(d: 5, h: 9)")
        #expect(StepBack.count("Cup", in: ["Cup.swift": text]) == 3)
        #expect(body(try blanked(text, 0)) == "let r = 3 Box(20)")
        #expect(body(try blanked(text, 1)) == "let r = 3 Box(20) .fillet(r)")
    }

    @Test func colourAndMaterialStay() throws {
        let text = file("        Box(20)\n            .fillet(3)\n            .color(\"#ff0000\")\n            .material(.pla)")
        #expect(body(try blanked(text, 0)) == "Box(20) .color(\"#ff0000\") .material(.pla)")
    }

    @Test func returnGoes() throws {
        #expect(body(try blanked(file("        let r = 3\n        return Box(20)\n            .fillet(r)"), 0)) == "let r = 3 Box(20)")
    }

    // there a step can't be told from the text alone
    @Test func notEveryBody() {
        func count(_ body: String) -> Int { StepBack.count("Cup", in: ["Cup.swift": file(body)]) }
        #expect(count("        if wall > 2 { Box(2) }\n        Box(3)") == 2)
        #expect(count("        if wall > 2 { return Box(2) }\n        return Box(3)") == 0)
        #expect(count("        guard wall > 2 else { return Box(2) }\n        return Box(3)") == 0)
        #expect(count("        func a() -> Box { Box(1) }\n        a()\n        Box(3)") == 0)
        #expect(StepBack.count("Cup", in: ["A.swift": file("        Box(3)"), "B.swift": file("        Box(3)")]) == 0)
    }

    @Test func oneProgramHasThemAll() throws {
        let text = file("        Box(20)\n            .fillet(3)", more: "    var after: Double { 3 }\n")
        let made = try #require(StepBack.switching(["Cup.swift": text], path: { "/x/\($0)" })["Cup.swift"])
        #expect(made.contains("switch Code2CADStep.of(\"Cup\") { case 0: code2cadStep0; default: code2cadStep1 }"))
        // what comes after the body is on its own line again
        let parts = made.components(separatedBy: "#sourceLocation(file: \"/x/Cup.swift\", line: ")
        #expect(parts.count == 4 && parts.last!.hasPrefix("9)\n     \n    var after"))
        #expect(scanSizes(["Cup.swift": made]).marks.map(\.field) == ["wall"])
    }

    // MARK: - a call added there

    private func added(_ call: String, after step: Int, _ name: String, _ text: String) throws -> String {
        let made = try StepEdit.add(call, to: "Cup", after: .init(step: step, name: name), in: [("Cup.swift", text)]).change
        var bytes = Array(text.utf8)
        bytes.insert(contentsOf: made.new.utf8, at: made.at)
        return String(decoding: bytes, as: UTF8.self)
    }

    @Test func goesRightAfterTheStep() throws {
        let text = file("        let r = 3\n        Box(20)  // é 👍\n            .fillet(r)\n            .hollow(wall: wall)")
        #expect(try added(".x()", after: 0, "Box", text) == text.replacing("// é 👍\n", with: "// é 👍\n            .x()\n"))
        #expect(try added(".x()", after: 1, "fillet", text) == text.replacing(".fillet(r)\n", with: ".fillet(r)\n            .x()\n"))
        let windows = text.replacing("\n", with: "\r\n")
        #expect(try added(".x()", after: 1, "fillet", windows) == windows.replacing(".fillet(r)\r\n", with: ".fillet(r)\r\n            .x()\r\n"))
    }

    @Test func onOneLine() throws {
        let text = file("        Box(20).fillet(3).hollow(wall: wall)")
        #expect(try added(".x()", after: 0, "Box", text) == text.replacing("Box(20)", with: "Box(20).x()"))
        #expect(try added(".x()", after: 1, "fillet", text) == text.replacing(".fillet(3)", with: ".fillet(3).x()"))
    }

    @Test func afterBraces() throws {
        let text = file("        Box(20)\n            .adding {\n                Box(3)\n            }\n            .fillet(1)")
        #expect(try added(".x()", after: 1, "adding", text) == text.replacing("            }\n", with: "            }\n            .x()\n"))
        let level = file("        Group {\n            Box(3)\n        }\n        .fillet(1)")
        #expect(try added(".x()", after: 0, "Group", level) == level.replacing("        }\n        .f", with: "        }\n        .x()\n        .f"))
    }

    @Test func onlyOnOneSolid() throws {
        let text = file("        Box(20)\n            .fillet(3)\n        Cylinder(d: 5, h: 9)\n            .chamfer(1)")
        #expect(try added(".x()", after: 1, "fillet", text) == text.replacing(".fillet(3)\n", with: ".fillet(3)\n            .x()\n"))
        #expect(throws: ConfigError.self) { try added(".x()", after: 2, "Cylinder", text) }
        #expect(throws: ConfigError.self) { try added(".x()", after: 1, "hollow", text) }  // the code is another
        #expect(throws: ConfigError.self) { try added(".x()", after: 9, "fillet", text) }
    }

    @Test func theToolsWriteThere() throws {
        let text = file("        Box(20)\n            .fillet(3)\n            .cut(on: .top) { Circle(d: 3) }")
        let files = [(path: "Cup.swift", text: text)], place = StepEdit.Place(step: 0, name: "Box")
        let round = try EdgeEdit.edits("fillet", 2, rule: ".top", named: true, below: nil, to: "Cup", after: place, in: files)
        #expect(round.call == ".fillet(rounding, edges: .top)" && round.edits.count == 1)
        let hollow = try EdgeEdit.edits("hollow", 2, rule: nil, named: false, below: nil, to: "Cup", after: place, in: files)
        #expect(hollow.call == ".hollow(wall: 2)")
        #expect(throws: ConfigError.self) {
            try EdgeEdit.edits("hollow", 2, rule: nil, named: false, below: nil, to: "Cup", after: place, in: [("Cup.swift", text.replacing(".fillet(3)", with: ".hollow(wall: 1)"))])
        }
        #expect(try HoleEdit.edits(.init(.circle, on: .top, width: 4), to: "Cup", after: place, in: files, package: nil, hasParts: true).find == ".cut(on: .top) { Circle(d: 4) }")
        let hollowed = [(path: "Cup.swift", text: text.replacing(".fillet(3)", with: ".hollow(wall: 1)"))]
        #expect(try !HoleEdit.look("Cup", after: place, in: hollowed).hollow)
        #expect(try HoleEdit.look("Cup", after: .init(step: 1, name: "hollow"), in: hollowed).hollow)
    }

    @Test func whatWentWrong() {
        #expect(StepProblems.of(["Rounding 5.0 mm failed on 4 edges, left sharp", "Outside 83.50 x 41.50 x 24.80 mm", "It holds a bar up to 24.7 mm thick"]).count == 1)
    }

    // MARK: - all examples

    static let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Examples")
    static let names = (try? FileManager.default.contentsOfDirectory(atPath: examples.path))?.filter { !$0.hasPrefix(".") }.sorted() ?? []

    @Test(arguments: names) func theExamples(_ name: String) throws {
        let example = Self.examples.appendingPathComponent(name)
        var parts = 0
        let sources = example.appendingPathComponent("Sources").path
        let paths = (FileManager.default.enumerator(atPath: sources)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(".swift") }
        let texts = try Dictionary(uniqueKeysWithValues: paths.map { ($0, try String(contentsOfFile: "\(sources)/\($0)", encoding: .utf8)) })
        for (path, text) in texts {
            for found in text.matches(of: /(?m)^struct (\w+): Solid\b/) {
                let owner = String(found.1)
                guard let body = StepBack.body(of: owner, in: texts) else { continue }
                parts += 1
                for (k, step) in body.steps.enumerated() {
                    // the same steps up to there, at the same places, and nothing after but its look
                    let now = try #require(StepBack.blanked(texts, owner, after: k))
                    #expect(now.text.utf16.count == texts[now.file]!.utf16.count)
                    let left = try #require(StepBack.body(of: owner, in: texts.merging([now.file: now.text]) { $1 }), "\(path) \(owner) \(k)").steps
                    #expect(left.prefix(k + 1).map(\.from) == body.steps.prefix(k + 1).map(\.from) && left.dropFirst(k + 1).allSatisfy { $0.kind == "look" }, "\(path) \(owner) \(k)")

                    // and a call added there is the next step
                    let files = texts.map { (path: $0.key, text: $0.value) }
                    guard let made = try? StepEdit.add(".fillet(1)", to: owner, after: .init(step: k, name: step.name), in: files) else { continue }
                    var bytes = Array(texts[made.file]!.utf8)
                    bytes.insert(contentsOf: made.change.new.utf8, at: made.change.at)
                    let next = try #require(StepBack.body(of: owner, in: texts.merging([made.file: String(decoding: bytes, as: UTF8.self)]) { $1 })).steps
                    #expect(next.map(\.name) == body.steps[...k].map(\.name) + ["fillet"] + body.steps[(k + 1)...].map(\.name), "\(path) \(owner) \(k)")
                }
            }
        }
        // sizes and constants are read from the switched code as from the files
        let switched = StepBack.switching(texts, path: { $0 })
        #expect(Set(scanSizes(switched).marks.map { "\($0.owner) \($0.field)" }) == Set(scanSizes(texts).marks.map { "\($0.owner) \($0.field)" }), "\(example.lastPathComponent)")
        #expect(parts > 0)
    }
}
