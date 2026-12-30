import Foundation
import Testing
@testable import StudioCore

@Suite struct StepMoveTests {
    private func file(_ body: String, end: String = "\n") -> String {
        "import LetCAD\n\nstruct Cup: Solid {\n    var wall = 2  // 1...5\n\n    var body: some Solid {\n\(body)\n    }\n}\n".replacing("\n", with: end)
    }
    private func steps(_ text: String) -> [CodeSteps.Step] { StepBack.steps("Cup", in: ["Cup.swift": text]) ?? [] }
    private func check(_ made: StepMove.Written, _ text: String) throws -> String {
        let now = try #require(made.edits[0].applied(to: text))
        #expect(made.edits[0].reversed.applied(to: now) == text)  // one undo
        #expect(now.contains(made.find))
        return now
    }
    private func moved(_ from: Int, _ to: Int, _ text: String) throws -> String {
        try check(StepMove.move(.init(owner: "Cup", from: from, to: to, names: steps(text).map(\.name)), in: [("Cup.swift", text)]), text)
    }
    private func removed(_ step: Int, _ text: String) throws -> String {
        try check(StepMove.remove(step, of: "Cup", names: steps(text).map(\.name), in: [("Cup.swift", text)]), text)
    }

    @Test func whatCanGoWhere() {
        func places(_ body: String) -> [[Int]?] { steps(file(body)).map(\.moves) }
        func gone(_ body: String) -> [Bool] { steps(file(body)).map(\.removes) }
        let box = "        Box(20)\n            .fillet(3)\n            .hollow(wall: 2)\n            .color(\"#ff0000\")"
        #expect(places(box) == [nil, [1, 3], [1, 3], [1, 3]] && gone(box) == [false, true, true, true])
        // the flat steps stay before what makes the solid, and the others after it
        let sketch = "        Circle(d: 50)\n            .fillet(1)\n            .offset(by: 2)\n            .extruded(h: 3)\n            .chamfer(1)\n            .hole(3)"
        #expect(places(sketch) == [nil, [1, 2], [1, 2], nil, [4, 5], [4, 5]] && gone(sketch) == [false, true, true, false, true, true])
        // a face of a solid pulled out is a step like the others
        #expect(places("        Box(20)\n            .extruded(onFace: .top, h: 3)\n            .chamfer(1)") == [nil, [1, 2], [1, 2]])
        // each solid has its own chain
        let two = "        Box(20)\n            .fillet(3)\n        if wall > 2 { Box(3) }\n        Cylinder(d: 5, h: 9)\n            .offset(z: 3)\n            .chamfer(1)"
        #expect(places(two) == [nil, nil, nil, nil, [4, 5], [4, 5]] && gone(two) == [false, true, true, false, true, true])
    }

    @Test func anIfIsRemovedWhenThereIsMore() throws {
        #expect(steps(file("        if wall > 2 { Box(3) }\n        else { Box(4) }")).allSatisfy { !$0.removes })
        let text = file("        Box(20)\n        // a foot\n        if wall > 2 {\n            Box(3)\n        }")
        #expect(try removed(1, text) == file("        Box(20)"))
    }

    @Test(arguments: ["\n", "\r\n"]) func linesOfTheirOwn(_ end: String) throws {
        let text = file("""
                    Box(20)  // é 👍
                        // round first,
                        // it is easier
                        .fillet(3)  // round

                        // room inside
                        .adding {
                            Box(3)  // in it
                        }
                        .hollow(wall: wall)  // last
            """, end: end)
        let last = try moved(1, 3, text)
        #expect(last == file("""
                    Box(20)  // é 👍

                        // room inside
                        .adding {
                            Box(3)  // in it
                        }
                        .hollow(wall: wall)  // last
                        // round first,
                        // it is easier
                        .fillet(3)  // round
            """, end: end))
        #expect(try moved(3, 1, last) == text)
        #expect(try moved(3, 1, text).contains("👍\(end)            .hollow(wall: wall)  // last\(end)            // round first,"))
        #expect(try removed(2, text) == file("""
                    Box(20)  // é 👍
                        // round first,
                        // it is easier
                        .fillet(3)  // round

                        .hollow(wall: wall)  // last
            """, end: end))
    }

    @Test func onOneLine() throws {
        let text = file("        Box(20).fillet(3).hollow(wall: 2)  // both")
        #expect(try moved(1, 2, text) == file("        Box(20).hollow(wall: 2).fillet(3)  // both"))
        #expect(try removed(1, text) == file("        Box(20).hollow(wall: 2)  // both"))
        #expect(try removed(2, text) == file("        Box(20).fillet(3)  // both"))
    }

    @Test func fromOneToTheOther() throws {
        // off the first line, onto a line of its own
        let first = file("        Box(20).adding {\n            Box(3)\n        }\n            .fillet(3)")
        #expect(try moved(1, 2, first) == file("        Box(20)\n            .fillet(3)\n            .adding {\n                Box(3)\n            }"))
        // and in between two on one line, where its comment can't go
        let between = file("        Box(20).fillet(3).hollow(wall: 2)\n            // small\n            .chamfer(1)  // so")
        #expect(try moved(3, 2, between) == file("        Box(20).fillet(3).chamfer(1).hollow(wall: 2)\n            // small\n              // so"))
        #expect(try moved(3, 2, between.replacing("            // small\n", with: "").replacing("  // so", with: "")) == file("        Box(20).fillet(3).chamfer(1).hollow(wall: 2)"))
    }

    @Test func oneThatIsOff() throws {
        let text = file("        Box(20)\n            /* off: .fillet(3) */  // round\n            .hollow(wall: 2)")
        let now = try moved(1, 2, text)
        #expect(now == file("        Box(20)\n            .hollow(wall: 2)\n            /* off: .fillet(3) */  // round"))
        #expect(steps(now).map(\.off) == [false, false, true])
        #expect(try removed(1, text) == file("        Box(20)\n            .hollow(wall: 2)"))
        #expect(try moved(2, 1, text) == file("        Box(20)\n            .hollow(wall: 2)\n            /* off: .fillet(3) */  // round"))
    }

    @Test func notWhatCantBe() throws {
        let text = file("        Circle(d: 5)\n            .fillet(1)\n            .extruded(h: 3)\n            .chamfer(1)")
        for (from, to) in [(0, 1), (1, 1), (1, 2), (2, 3), (3, 1), (3, 4), (9, 1), (-1, 1)] {
            #expect(throws: ConfigError.self, "\(from) to \(to)") { try moved(from, to, text) }
        }
        #expect(throws: ConfigError.self) { try removed(0, text) }
        #expect(throws: ConfigError.self) { try removed(2, text) }
        #expect(throws: ConfigError.self) { try StepMove.remove(1, of: "Cup", names: ["Circle"], in: [("Cup.swift", text)]) }
        // a comment over several lines isn't cut in two
        let long = file("        Box(20)\n            .fillet(3) /* one\n            two */\n            .hollow(wall: 2)\n            .chamfer(1)")
        #expect(throws: ConfigError.self) { try moved(3, 2, long.replacing("(wall: 2)\n", with: "(wall: 2) /* a\n b */\n")) }
    }

    // each step to each place it can go: the same steps in the new order, and the same code after the way back
    @Test(arguments: StepBackTests.names) func theExamples(_ name: String) throws {
        let sources = StepBackTests.examples.appendingPathComponent("\(name)/Sources").path
        let paths = (FileManager.default.enumerator(atPath: sources)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(".swift") }
        let texts = try Dictionary(uniqueKeysWithValues: paths.map { ($0, try String(contentsOfFile: "\(sources)/\($0)", encoding: .utf8)) })
        let files = texts.map { ($0.key, $0.value) }
        for owner in Set(texts.values.flatMap { $0.matches(of: /(?m)^struct (\w+): Solid\b/).map { String($0.1) } }) {
            guard let all = StepBack.steps(owner, in: texts) else { continue }
            let names = all.map(\.name)
            for (k, step) in all.enumerated() {
                if step.removes {
                    let made = try #require(try? StepMove.remove(k, of: owner, names: names, in: files), "\(owner) without \(k)"), now = try check(made, texts[made.file]!)
                    #expect(StepBack.steps(owner, in: texts.merging([made.file: now]) { $1 })?.map(\.name) == names.indices.filter { $0 != k }.map { names[$0] }, "\(owner) \(k)")
                }
                guard let range = step.moves else { continue }
                for to in range[0]...range[1] where to != k {
                    let made = try #require(try? StepMove.move(.init(owner: owner, from: k, to: to, names: names), in: files), "\(owner) \(k) to \(to)"), now = try check(made, texts[made.file]!)
                    let after = texts.merging([made.file: now]) { $1 }, read = try #require(StepBack.steps(owner, in: after), "\(owner) \(k) to \(to)")
                    #expect(read.map(\.name) == StepMove.order(names.count, k, to).map { names[$0] }, "\(owner) \(k) to \(to)")
                    #expect(read[to].moves == range && now.split(separator: "\n", omittingEmptySubsequences: false).allSatisfy { $0.count < 200 })
                }
            }
        }
    }
}
