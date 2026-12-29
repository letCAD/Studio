import Foundation

// A part as it was right after one of the steps of its code, see CodeSteps: the code with what comes later in the `body`
// blanked out. Lines and offsets stay the same, so what the model says of its code is right for the files too.
// Steps go by their place in the list, from 0, and only the ones of the `body` itself count, not those inside another
public enum StepBack {
    struct Body {
        let owner, file: String
        let open, close: Int  // its braces, UTF-16
        let steps: [CodeSteps.Step]  // the ones that are off in the code too
        let text: String  // the file, with those in it as if they were on
    }

    // how many steps the part's body has, 0 when it can't be shown at one of them
    public static func count(_ owner: String, in texts: [String: String]) -> Int { body(of: owner, in: texts)?.steps.count ?? 0 }

    public static func name(_ step: Int, of owner: String, in texts: [String: String]) -> String? {
        body(of: owner, in: texts).flatMap { $0.steps.indices.contains(step) ? $0.steps[step].name : nil }
    }

    // the steps for the list, as body(of:) has them
    public static func steps(_ owner: String, in texts: [String: String]) -> [CodeSteps.Step]? { body(of: owner, in: texts)?.steps }

    // nil when it isn't clear what the body is made of: there are several, or it isn't only solids one after the other
    static func body(of owner: String, in texts: [String: String]) -> Body? {
        let found = texts.filter { $0.key.hasSuffix(".swift") }.flatMap { file, text in bodies(text).filter { $0.owner == owner }.map { (file, text, $0.open, $0.close) } }
        guard found.count == 1 else { return nil }
        let (file, written, open, close) = found[0]
        func read(_ text: String) -> [CodeSteps.Step]? {
            CodeSteps.parts(texts: texts.merging([file: text]) { $1 }, layers: [(owner, nil, "struct \(owner)")]).first.flatMap { $0.file == file ? $0.steps : nil }
        }
        guard let (text, steps) = StepOff.uncovered(written, open, close, read) else { return nil }
        let clean = EdgeEdit.masked(text)
        // the compiled copy collects the solids itself, which Swift doesn't do in a body with these
        guard !clean.slice(utf16: open, close).contains(/\b(?:func|struct|class|enum|guard)\b/),
              steps.allSatisfy({ $0.from > open && $0.to < close && !($0.kind == "logic" && clean.slice(utf16: $0.from, $0.to).contains(/\breturn\b/)) }) else { return nil }
        return Body(owner: owner, file: file, open: open, close: close, steps: StepMove.marked(StepOff.marked(steps)), text: text)
    }

    private static func bodies(_ text: String) -> [(owner: String, open: Int, close: Int)] {
        let clean = EdgeEdit.masked(text), units = Units(clean), types = EdgeEdit.types(clean)
        return clean.matches(of: /\bvar\s+body\s*:\s*some\s+Solid\s*\{/).compactMap { found in
            let open = clean.utf16Offset(of: found.range.upperBound) - 1, close = EdgeRules.closing(units, open)
            guard close > open, let owner = types.filter({ $0.open < open && $0.close > close }).max(by: { $0.open < $1.open }) else { return nil }
            return (owner.name, open, close)
        }
    }

    // the file with the part's body, as the part was after that step
    public static func blanked(_ texts: [String: String], _ owner: String, after step: Int) -> (file: String, text: String)? {
        guard let body = body(of: owner, in: texts), body.steps.indices.contains(step) else { return nil }
        return (body.file, blanked(body.text, body, after: step))
    }

    // its colour, its material and its name are kept when they come later, as they don't change the shape
    static func blanked(_ text: String, _ body: Body, after step: Int) -> String {
        var units = Array(text.utf16)
        func blank(_ from: Int, _ to: Int) { for i in from..<max(from, to) where units[i] != 10 && units[i] != 13 { units[i] = 32 } }
        var at = body.steps[step].to
        for later in body.steps[(step + 1)...].prefix(while: { !$0.starts }) where later.kind == "look" {
            blank(at, later.from)
            at = later.to
        }
        blank(at, body.close)
        // a `return` would keep the solids from being collected
        let clean = Units(EdgeEdit.masked(text))
        for start in body.steps.filter(\.starts).map(\.from) {
            var i = start
            while i > body.open, clean.is(i - 1, " ") || clean.is(i - 1, "\n") || clean.is(i - 1, "\t") || clean.is(i - 1, "\r") { i -= 1 }
            if i - 6 > body.open, String(decoding: clean.u[(i - 6)..<i], as: UTF16.self) == "return" { blank(i - 6, i) }
        }
        return String(decoding: units, as: UTF16.self)
    }

    // MARK: - every step in one program

    // The code with each part's body after each of its steps beside the whole one. Which of them is made is asked when the
    // program starts, so another step or size needs no compile. Lines and columns said by the code are those of the files.
    // path: of a file, for Swift's messages
    // eyes: each step can be left out too, see StepOff
    public static func switching(_ texts: [String: String], eyes: Bool = true, path: (String) -> String) -> [String: String] {
        var out = texts
        for (file, text) in texts where file.hasSuffix(".swift") && text.contains(letCADImport) {
            let found = bodies(text).compactMap { body(of: $0.owner, in: texts) }.filter { $0.steps.count > 1 }.sorted { $0.open > $1.open }
            for body in found { out[file] = switching(out[file]!, body, eyes, path(file)) }
        }
        return out
    }

    // text: the file with the bodies further down done already
    private static func switching(_ text: String, _ body: Body, _ eyes: Bool, _ path: String) -> String {
        let written = eyes ? body.text : text
        func place(_ at: Int, _ first: String = "") -> String {  // goes on there: its line, and spaces up to its column
            let before = written.slice(utf16: 0, at)
            return "\n#sourceLocation(file: \"\(path.replacing("\\", with: "\\\\").replacing("\"", with: "\\\""))\", line: \(before.utf8.count { $0 == 10 } + 1))\n"
                + String(repeating: " ", count: max(0, before.utf16.reversed().prefix { $0 != 10 }.count - first.utf16.count)) + first
        }
        let kept = body.steps.indices.map { last in
            // without eyes, a step that is commented out stays so: the part is as after the one before
            let last = eyes ? last : body.steps[...last].lastIndex { !$0.off } ?? 0, code = blanked(written, body, after: last)
            guard eyes else { return code.slice(utf16: body.open + 1, body.close) }
            var out = "", at = body.open + 1
            for (k, step) in body.steps.enumerated() where k <= last && step.switches {
                let isChange = !step.starts
                out += code.slice(utf16: at, step.from) + (isChange ? ".code2cadStep(\"\(body.owner)\", \(k)) {" : "if Code2CADStep.isOn(\"\(body.owner)\", \(k)) {") + place(step.from, isChange ? "$0" : "")
                    + code.slice(utf16: step.from, step.to) + (isChange ? "}" : "\n}")
                at = step.to
            }
            return out + code.slice(utf16: at, body.close)
        }
        let choices = body.steps.indices.map { "\($0 == body.steps.count - 1 ? "default" : "case \($0)"): code2cadStep\($0)" }.joined(separator: "; ")
        let bodies = kept.enumerated().map { "\n@Code2CADStepBuilder var code2cadStep\($0.offset): some Solid {" + place(body.open + 1) + $0.element + "}" }.joined()
        return text.slice(utf16: 0, body.open + 1) + " switch Code2CADStep.of(\"\(body.owner)\") { \(choices) } }" + bodies
            + place(body.close + 1) + text.slice(utf16: body.close + 1, text.utf16.count)
    }

    public static let asking = "CODE2CAD_STEP"  // the program's environment has the struct and the step
    public static func asked(_ owner: String, _ step: Int, off: [Int] = []) -> String { ([owner, "\(step)"] + off.map(String.init)).joined(separator: " ") }
    public static let isFlat = "STEP\tflat"  // printed when there is only a sketch at that step
    public static let isNeeded = "STEP\tneeded"  // a step that is off, but makes the solid or changes its sketch
    public static let choosingFile = "code2cadStep.swift"

    // Compiled with them. A step can leave only a sketch, `Circle(d: 5)` before `.extruded(h: 3)`, which is shown as a thin
    // sheet. The chamfer of 0 mm says which edges are there, as in EdgeEdit.marking
    public static let choosing = """
    // generated by code2CAD, changes are overwritten
    import Foundation
    import Kernel
    import LetCAD

    enum Code2CADStep {
        static let asked = (ProcessInfo.processInfo.environment["\(asking)"] ?? "").split(separator: " ").map(String.init)
        static func of(_ owner: String) -> Int { asked.count > 1 && asked[0] == owner ? Int(asked[1]) ?? -1 : -1 }
        static let off = Set(asked.dropFirst(2).compactMap { Int($0) })
        static func isOn(_ owner: String, _ step: Int) -> Bool { !(off.contains(step) && asked[0] == owner) }
    }

    extension Solid {
        func code2cadStep(_ owner: String, _ step: Int, _ change: (Self) -> some Solid) -> Group {
            SolidBuilder.buildFinalResult([Code2CADStep.isOn(owner, step) ? change(self) as any Solid : self])
        }
    }
    extension Profile {
        func code2cadStep<Changed>(_ owner: String, _ step: Int, _ change: (Self) -> Changed) -> Changed {
            if !Code2CADStep.isOn(owner, step) { print("\(isNeeded.replacing("\t", with: "\\t"))") }
            return change(self)
        }

        // the outline as it is there, when it is the one asked for: the edges of its flat face, as points, see StepSketch
        func \(StepSketch.mark)(_ id: String) -> Self {
            if id == Code2CADStep.sketch { Code2CADStep.draw(self) }
            return self
        }
    }
    extension Code2CADStep {
        static let sketch = ProcessInfo.processInfo.environment["\(StepSketch.asking)"]
        nonisolated(unsafe) static var drawn: Set<String> = []

        static func draw(_ profile: some Profile) {
            guard drawn.count < \(StepSketch.most) else { return }
            let faces = profile.extruded(h: 1).build().parts.flatMap { $0.shape.subShapes(ofType: .face) }
                .filter { face in face.bounds.map { abs($0.min.z) < 1e-3 && abs($0.max.z) < 1e-3 } ?? false }
            let loops = faces.flatMap { $0.subShapes(ofType: .wire) }.compactMap { Wire($0) }.map { wire in
                (0..<wire.orderedEdgeCount).compactMap { wire.orderedEdgePoints(at: $0) }
                    .map { $0.map { "\\($0.x),\\($0.y)" }.joined(separator: " ") }.joined(separator: ";")
            }
            let line = "\(StepSketch.answer.replacing("\t", with: "\\t"))" + loops.joined(separator: "|")
            if drawn.insert(line).inserted { print(line) }
        }
    }

    @resultBuilder
    enum Code2CADStepBuilder {
        static func buildExpression(_ solid: some Solid, file: String = #fileID, line: Int = #line, column: Int = #column) -> [any Solid] {
            SolidBuilder.buildExpression(solid.chamfer(0, file: "code2cad-\\(Code2CADStep.asked.first ?? "")", line: 1), file: file, line: line, column: column)
        }
        @_disfavoredOverload
        static func buildExpression(_ profile: some Profile, file: String = #fileID, line: Int = #line, column: Int = #column) -> [any Solid] {
            print("\(isFlat.replacing("\t", with: "\\t"))")
            return SolidBuilder.buildExpression(profile.extruded(h: 0.1), file: file, line: line, column: column)
        }
        @_disfavoredOverload
        static func buildExpression<Other>(_ other: Other, file: String = #fileID, line: Int = #line, column: Int = #column) -> [any Solid] { [] }
        static func buildBlock(_ parts: [any Solid]...) -> [any Solid] { parts.flatMap { $0 } }
        static func buildOptional(_ part: [any Solid]?) -> [any Solid] { part ?? [] }
        static func buildEither(first: [any Solid]) -> [any Solid] { first }
        static func buildEither(second: [any Solid]) -> [any Solid] { second }
        static func buildArray(_ parts: [[any Solid]]) -> [any Solid] { parts.flatMap { $0 } }
        static func buildLimitedAvailability(_ part: [any Solid]) -> [any Solid] { part }
        static func buildFinalResult(_ parts: [any Solid]) -> Group { SolidBuilder.buildFinalResult(parts) }
    }

    """
}
