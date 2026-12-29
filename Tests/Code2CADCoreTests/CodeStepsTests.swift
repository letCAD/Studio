import Foundation
import Testing
@testable import Code2CADCore

@Suite struct CodeStepsTests {
    private func steps(_ body: String, more: String = "", files: [String: String] = [:]) throws -> (text: String, steps: [CodeSteps.Step]) {
        let text = "import LetCAD\n\nstruct Box1: Solid {\n    var body: some Solid {\n\(body)\n    }\n\(more)\n}\n"
        let parts = CodeSteps.parts(texts: files.merging(["Box1.swift": text]) { a, _ in a }, layers: [("Box 1", "Box1.swift", "struct Box1")])
        return (text, try #require(parts.first).steps)
    }

    private func outline(_ steps: [CodeSteps.Step]) -> String {
        steps.map { $0.steps.isEmpty ? $0.title : "\($0.title)[\(outline($0.steps))]" }.joined(separator: " ")
    }

    @Test func oneAfterTheOther() throws {
        let (text, steps) = try steps("        Box(60, 40, 12)\n            .fillet(4, edges: .vertical)  // soft\n            .hollow(wall: 2, open: .top)\n            .cut(on: .front) { Circle(d: 5).at(x: 3) }")
        #expect(outline(steps) == "Box Round Hollow Cut[Circle Place]")
        #expect(steps.map(\.line) == [5, 6, 7, 8])
        #expect(steps.map(\.detail) == ["60, 40, 12", "4, edges: .vertical", "wall: 2, open: .top", "on: .front"])
        #expect(steps.map(\.starts) == [true, false, false, false])
        #expect(text.slice(utf16: steps[1].from, steps[1].to) == ".fillet(4, edges: .vertical)")
        #expect(text.slice(utf16: steps[3].from, steps[3].to) == ".cut(on: .front) { Circle(d: 5).at(x: 3) }")
    }

    @Test func placesCountAsTheBrowserDoes() throws {
        let (text, steps) = try steps("        Text(\"é 👍 ) {\", size: 4) /* ( */ .extruded(h: 2)")
        #expect(outline(steps) == "Text Extrude")
        #expect(steps[0].detail == "\"é 👍 ) {\", size: 4")
        #expect(text.slice(utf16: steps[1].from, steps[1].to) == ".extruded(h: 2)")
    }

    @Test func namesOpenUp() throws {
        let (text, steps) = try steps("        let rim = Circle(d: 9).offset(by: 2)\n        Revolved(half)\n            .adding { foot.offset(z: 3) }\n        rim.extruded(h: 3)",
                                      more: "    var foot: some Solid {\n        Box(2)\n    }\n    var half: Outline { Outline.regular(6) }")
        #expect(outline(steps) == "Revolved[half[Outline.regular]] Add[foot[Box] Move] rim[Circle Move] Extrude")
        #expect(steps[2].starts)
        let foot = steps[1].steps[0]
        #expect(text.slice(utf16: foot.steps[0].from, foot.steps[0].to) == "Box(2)")
    }

    // as pulling a face and sketching on one write it
    @Test func whatTheToolsWrite() throws {
        let (_, steps) = try steps("        Box(20)\n            .extrude(on: Face.top.and(Faces { $0.area > 5 }), h: 3) { Outline(from: [0, 0], .line(to: [4, 0]), .line(to: [4, 4])) }\n            .cut(on: .front, depth: 2) { Rectangle(4, 4).fillet(1) }")
        #expect(outline(steps) == "Box Extrude[Outline] Cut[Rectangle Round]")
        #expect(steps.map(\.kind) == ["shape", "add", "cut"])
    }

    @Test func conditionsAndLoopsAreOneStep() throws {
        let (_, steps) = try steps("        for i in 0..<3 {\n            Box(1).offset(x: i)\n        }\n        if tall { Box(2) } else if wide { Box(3) } else { Box(4) }\n        Box(5)")
        #expect(outline(steps) == "For each[Box Move] If[Box If[Box Otherwise[Box]]] Box")
        #expect(steps[0].detail == "i in 0..<3")
    }

    @Test func otherStructsAreInTheirFile() throws {
        let (_, steps) = try steps("        Lid(height: 3).offset(z: 4)", files: ["Lid.swift": "struct Lid: Solid {\n    var body: some Solid { Box(1).fillet(1) }\n}\n"])
        #expect(outline(steps) == "Lid[Box Round] Move")
        #expect(steps[0].file == "Box1.swift" && steps[0].steps.map(\.file) == ["Lid.swift", "Lid.swift"])
    }

    @Test func whatIsNotAChainIsShownAsCode() throws {
        let (_, steps) = try steps("        left ? Box(1) : Box(2)")
        #expect(steps.map(\.kind) == ["code"])
        #expect(steps[0].detail == "left ? Box(1) : Box(2)")
    }

    @Test func aStructInsideItselfEnds() throws {
        let (_, steps) = try steps("        Box1().fillet(1)")
        #expect(outline(steps) == "Box1 Round")
    }

    // half-typed code is asked for at each key: it must always answer
    @Test(.timeLimit(.minutes(1))) func anyStartOfAFileAnswers() throws {
        let text = "struct A: Solid {\n    var body: some Solid {\n        let a = Box(1), b = \"x\"\n        for i in [1] { a.offset(x: i) }\n        if b { a } else { Box(2) }\n        return a.adding { foot }.cut(on: .top) { i in Circle(d: 1) }\n    }\n    func foot(_ a: Int) -> some Solid { Box(a) }\n}\n"
        for end in 0...text.count {
            for tail in ["", "\n    }\n}\n"] {
                _ = CodeSteps.parts(texts: ["A.swift": String(text.prefix(end)) + tail], layers: [("A", "A.swift", "struct A")])
            }
        }
    }

    // every example's part whose code is a struct has steps, and each step's place starts with its name
    @Test func theExamples() throws {
        let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Examples")
        var parts = 0
        for example in try FileManager.default.contentsOfDirectory(at: examples, includingPropertiesForKeys: nil) {
            let sources = example.appendingPathComponent("Sources").path
            let paths = (FileManager.default.enumerator(atPath: sources)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix(".swift") }
            let texts = try Dictionary(uniqueKeysWithValues: paths.map { ($0, try String(contentsOfFile: "\(sources)/\($0)", encoding: .utf8)) })
            for (path, text) in texts {
                for found in text.matches(of: /(?m)^struct (\w+): (?:Solid|Assembly)\b/) {
                    let part = try #require(CodeSteps.parts(texts: texts, layers: [(String(found.1), path, "struct \(found.1)")]).first, "\(path) \(found.1)")
                    parts += 1
                    func check(_ step: CodeSteps.Step) {
                        let code = texts[step.file]!.slice(utf16: step.from, step.to)
                        #expect(code.hasPrefix(step.name) || code.hasPrefix(".\(step.name)"), "\(path): \(step)")
                        step.steps.forEach(check)
                    }
                    part.steps.forEach(check)
                    if ProcessInfo.processInfo.environment["PRINT_STEPS"] != nil { print(example.lastPathComponent, found.1, outline(part.steps)) }
                }
            }
        }
        #expect(parts > 40)
    }
}
