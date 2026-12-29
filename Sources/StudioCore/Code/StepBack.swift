import Foundation

// A part as it was right after one of the steps of its code, see CodeSteps: the code with what comes later in the `body`
// blanked out. Lines and offsets stay the same, so what the model says of its code is right for the files too.
// Steps go by their place in the list, from 0, and only the ones of the `body` itself count, not those inside another
public enum StepBack {
    struct Body {
        let owner, file: String
        let open, close: Int  // its braces, UTF-16
        let steps: [CodeSteps.Step]
    }

    // how many steps the part's body has, 0 when it can't be shown at one of them
    public static func count(_ owner: String, in texts: [String: String]) -> Int { body(of: owner, in: texts)?.steps.count ?? 0 }

    public static func name(_ step: Int, of owner: String, in texts: [String: String]) -> String? {
        body(of: owner, in: texts).flatMap { $0.steps.indices.contains(step) ? $0.steps[step].name : nil }
    }

    // nil when it isn't clear what the body is made of: there are several, or it isn't only solids one after the other
    static func body(of owner: String, in texts: [String: String]) -> Body? {
        let found = texts.filter { $0.key.hasSuffix(".swift") }.flatMap { file, text in bodies(text).filter { $0.owner == owner }.map { (file, text, $0.open, $0.close) } }
        guard found.count == 1, let part = CodeSteps.parts(texts: texts, layers: [(owner, nil, "struct \(owner)")]).first, part.file == found[0].0 else { return nil }
        let (file, text, open, close) = found[0], clean = EdgeEdit.masked(text)
        // the compiled copy collects the solids itself, which Swift doesn't do in a body with these
        guard !clean.slice(utf16: open, close).contains(/\b(?:func|struct|class|enum|guard)\b/),
              part.steps.allSatisfy({ $0.from > open && $0.to < close && !($0.kind == "logic" && clean.slice(utf16: $0.from, $0.to).contains(/\breturn\b/)) }) else { return nil }
        return Body(owner: owner, file: file, open: open, close: close, steps: part.steps)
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
        return (body.file, blanked(texts[body.file]!, body, after: step))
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
    public static func switching(_ texts: [String: String], path: (String) -> String) -> [String: String] {
        var out = texts
        for (file, text) in texts where file.hasSuffix(".swift") && text.contains(letCADImport) {
            let found = bodies(text).compactMap { body(of: $0.owner, in: texts) }.filter { $0.steps.count > 1 }.sorted { $0.open > $1.open }
            for body in found { out[file] = switching(out[file]!, body, written: text, path(file)) }
        }
        return out
    }

    // text: the file with the bodies further down done already, written: as it was
    private static func switching(_ text: String, _ body: Body, written: String, _ path: String) -> String {
        func place(_ at: Int) -> String {  // goes on there: its line, and spaces up to its column
            let before = written.slice(utf16: 0, at)
            return "\n#sourceLocation(file: \"\(path.replacing("\\", with: "\\\\").replacing("\"", with: "\\\""))\", line: \(before.utf8.count { $0 == 10 } + 1))\n"
                + String(repeating: " ", count: before.utf8.reversed().prefix { $0 != 10 }.count)
        }
        let kept = body.steps.indices.map { blanked(written, body, after: $0).slice(utf16: body.open + 1, body.close) }
        let choices = body.steps.indices.map { "\($0 == body.steps.count - 1 ? "default" : "case \($0)"): code2cadStep\($0)" }.joined(separator: "; ")
        let bodies = kept.enumerated().map { "\n@Code2CADStepBuilder var code2cadStep\($0.offset): some Solid {" + place(body.open + 1) + $0.element + "}" }.joined()
        return text.slice(utf16: 0, body.open + 1) + " switch Code2CADStep.of(\"\(body.owner)\") { \(choices) } }" + bodies
            + place(body.close + 1) + text.slice(utf16: body.close + 1, text.utf16.count)
    }

    public static let asking = "CODE2CAD_STEP"  // the program's environment has the struct and the step
    public static func asked(_ owner: String, _ step: Int) -> String { "\(owner) \(step)" }
    public static let isFlat = "STEP\tflat"  // printed when there is only a sketch at that step
    public static let choosingFile = "code2cadStep.swift"

    // Compiled with them. A step can leave only a sketch, `Circle(d: 5)` before `.extruded(h: 3)`, which is shown as a thin
    // sheet. The chamfer of 0 mm says which edges are there, as in EdgeEdit.marking
    public static let choosing = """
    // generated by code2CAD, changes are overwritten
    import Foundation
    import LetCAD

    enum Code2CADStep {
        static let asked = (ProcessInfo.processInfo.environment["\(asking)"] ?? "").split(separator: " ").map(String.init)
        static func of(_ owner: String) -> Int { asked.count == 2 && asked[0] == owner ? Int(asked[1]) ?? -1 : -1 }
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
