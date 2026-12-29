import Foundation
import Testing
@testable import StudioCore

@Suite struct StepOffTests {
    private func file(_ body: String, end: String = "\n") -> String {
        "import LetCAD\n\nstruct Cup: Solid {\n    var wall = 2  // 1...5\n\n    var body: some Solid {\n\(body)\n    }\n}\n".replacing("\n", with: end)
    }
    private func steps(_ text: String) -> [CodeSteps.Step] { StepBack.steps("Cup", in: ["Cup.swift": text]) ?? [] }
    private func kept(_ off: Set<Int>, _ text: String) throws -> String {
        let made = try StepOff.keep(off, of: "Cup", names: steps(text).map(\.name), in: [("Cup.swift", text)])
        let now = try #require(made.edits[0].applied(to: text))
        #expect(made.edits[0].reversed.applied(to: now) == text)  // one undo
        #expect(now.contains(made.find))
        return now
    }

    @Test func whatHasAnEye() {
        func eyes(_ body: String) -> [Bool] { steps(file(body)).map(\.switches) }
        #expect(eyes("        Box(20)\n            .fillet(3)\n            .color(\"#ff0000\")\n            .hollow(wall: 2)") == [false, true, false, true])
        #expect(eyes("        Circle(d: 5)\n            .fillet(1)\n            .extruded(h: 3)\n            .chamfer(1)") == [false, false, false, true])
        #expect(eyes("        Box(20)\n        if wall > 2 { Box(3) }\n        Cylinder(d: 5, h: 9)\n            .offset(z: 3)") == [false, true, false, true])
    }

    @Test(arguments: ["\n", "\r\n"]) func keptAndBack(_ end: String) throws {
        let text = file("        Box(20)  // é 👍\n            .fillet(3)  // round\n            .adding {\n                Box(3)\n            }\n            .hollow(wall: wall)", end: end)
        let now = try kept([1, 2], text)
        #expect(now.contains("/* off: .fillet(3) */  // round") && now.contains("/* off: .adding {"))
        #expect(steps(now).map(\.off) == [false, true, true, false])
        #expect(steps(now).map(\.name) == steps(text).map(\.name) && steps(now).map(\.line) == steps(text).map(\.line))
        #expect(StepOff.off("Cup", in: ["Cup.swift": now]) == [1, 2])
        // as if they were on, apart from the blanks, which is what is compiled
        #expect(StepOff.uncovered(["Cup.swift": now])["Cup.swift"]!.replacing(/\s+/, with: "") == text.replacing(/\s+/, with: ""))
        #expect(try kept([], now) == text)
        #expect(try kept([2, 3], now).contains(" .fillet(3)  // round"))
    }

    @Test func oneLineAndAnIf() throws {
        let text = file("        Box(20).fillet(3).hollow(wall: 2)\n        if wall > 2 {\n            Box(3)\n        }")
        #expect(try kept([1], text) == text.replacing(".fillet(3)", with: "/* off: .fillet(3) */"))
        #expect(steps(try kept([3], text)).map(\.off) == [false, false, false, true])
    }

    @Test func notWhatCantBe() throws {
        let text = file("        Box(20)\n            .fillet(3)\n            .adding { Box(2) /* small */ }")
        #expect(throws: ConfigError.self) { try kept([0], text) }
        #expect(throws: ConfigError.self) { try kept([2], text) }  // comments in comments aren't read
        #expect(throws: ConfigError.self) { try kept([], text) }
        #expect(throws: ConfigError.self) { try StepOff.keep([1], of: "Cup", names: ["Box"], in: [("Cup.swift", text)]) }
    }

    // only what is a step by itself is one; the rest stays a comment
    @Test func otherComments() {
        let text = file("        Box(20)\n            /* off: .fillet(3) and .cut */\n            /* off: .color(\"#ff0000\") */\n            /* .chamfer(1) */\n            .hollow(wall: 2)")
        #expect(steps(text).map(\.name) == ["Box", "hollow"] && steps(text).allSatisfy { !$0.off })
        #expect(StepOff.uncovered(["Cup.swift": text])["Cup.swift"] == text)
    }

    @Test func aCallAfterOneThatIsOff() throws {
        let text = file("        Box(20)\n            /* off: .hollow(wall: 2) */\n            .fillet(3)")
        let files = [(path: "Cup.swift", text: text)]
        let made = try StepEdit.add(".x()", to: "Cup", after: .init(step: 1, name: "hollow"), in: files).change
        var bytes = Array(text.utf8)
        bytes.insert(contentsOf: made.new.utf8, at: made.at)
        #expect(String(decoding: bytes, as: UTF8.self) == text.replacing("*/\n", with: "*/\n            .x()\n"))
        // it isn't hollow, so it can be hollowed
        #expect(try EdgeEdit.edits("hollow", 2, rule: nil, named: false, below: nil, to: "Cup", after: .init(step: 1, name: "hollow"), in: files).call == ".hollow(wall: 2)")
    }

    @Test func theProgram() throws {
        let text = file("        Box(20)\n            .fillet(3)\n        if wall > 2 { Box(3) }")
        let made = try #require(StepBack.switching(["Cup.swift": text], path: { "/x/\($0)" })["Cup.swift"])
        // the call is where it is in the file, for what the model says of its code
        #expect(made.contains(".code2cadStep(\"Cup\", 1) {\n#sourceLocation(file: \"/x/Cup.swift\", line: 8)\n          $0.fillet(3)}"))
        #expect(made.contains("if Code2CADStep.isOn(\"Cup\", 2) {"))
        #expect(StepBack.asked("Cup", 2, off: [1, 2]) == "Cup 2 1 2")
        #expect(try !#require(StepBack.switching(["Cup.swift": text], eyes: false, path: { $0 })["Cup.swift"]).contains("code2cadStep(\""))
    }

    // each step that can be off, kept in the code, is the same step again
    @Test(arguments: StepBackTests.names) func theExamples(_ name: String) throws {
        let sources = StepBackTests.examples.appendingPathComponent("\(name)/Sources").path
        let paths = (FileManager.default.enumerator(atPath: sources)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(".swift") }
        let texts = try Dictionary(uniqueKeysWithValues: paths.map { ($0, try String(contentsOfFile: "\(sources)/\($0)", encoding: .utf8)) })
        for owner in Set(texts.values.flatMap { $0.matches(of: /(?m)^struct (\w+): Solid\b/).map { String($0.1) } }) {
            guard let all = StepBack.steps(owner, in: texts) else { continue }
            for (k, step) in all.enumerated() where step.switches {
                guard let made = try? StepOff.keep([k], of: owner, names: all.map(\.name), in: texts.map { ($0.key, $0.value) }) else { continue }
                let now = try #require(made.edits[0].applied(to: texts[made.file]!)), after = texts.merging([made.file: now]) { $1 }
                let read = try #require(StepBack.steps(owner, in: after), "\(owner) \(k)")
                #expect(read.map(\.name) == all.map(\.name) && read.map(\.off) == all.indices.map { $0 == k }, "\(owner) \(k)")
                let back = try StepOff.keep([], of: owner, names: all.map(\.name), in: after.map { ($0.key, $0.value) })
                #expect(back.edits[0].applied(to: now) == texts[made.file]!, "\(owner) \(k)")
            }
        }
    }
}
