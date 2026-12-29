import Foundation

// Steps of a part's body that are off: the part is made without them, see StepBack. In the viewer that leaves the code as it
// is. Kept, they are comments in it, `/* off: .fillet(3) */`, which still are steps in the list, so the eye there
// brings them back. A comment written differently stays a comment
public enum StepOff {
    static let opening = "/* off: ", closing = " */"

    // The part can be shown without a change to a solid, an `if` or a loop. Not without what makes the solid: its first
    // shape, and all of its sketch. A colour, a material or a name doesn't change the shape
    static func marked(_ steps: [CodeSteps.Step]) -> [CodeSteps.Step] {
        var steps = steps
        for i in steps.indices {
            let step = steps[i], isSketch = steps[i...].enumerated().prefix { $0.offset == 0 || !$0.element.starts }.contains { ["extruded", "extrude", "revolved"].contains($0.element.name) }
            steps[i].switches = step.kind == "logic" || (!step.starts && step.kind != "look" && !step.name.isEmpty && !isSketch)
        }
        return steps
    }

    // The text with the steps that are commented out in this body as if they were on, at the same places, and all its steps.
    // read: the steps of a text
    static func uncovered(_ text: String, _ open: Int, _ close: Int, _ read: (String) -> [CodeSteps.Step]?) -> (text: String, steps: [CodeSteps.Step])? {
        let found = comments(text, open, close)
        guard !found.isEmpty else { return read(text).map { (text, $0) } }
        func isStep(_ comment: Comment, _ steps: [CodeSteps.Step]) -> Bool { steps.contains { $0.from == comment.from && $0.to == comment.to } }
        // what isn't a step by itself stays a comment
        let all = read(uncovered(text, found)).map(marked) ?? []
        let kept = found.filter { isStep($0, all.filter(\.switches)) }, now = uncovered(text, kept)
        guard var steps = read(now), kept.allSatisfy({ isStep($0, steps) }) else { return read(text).map { (text, $0) } }
        for i in steps.indices { steps[i].off = kept.contains { $0.from == steps[i].from } }
        return (now, steps)
    }

    // the files, with the steps that are off as if they were on
    public static func uncovered(_ texts: [String: String]) -> [String: String] {
        var out = texts
        for (file, text) in texts where file.hasSuffix(".swift") && text.contains(opening) {
            for owner in Set(EdgeEdit.types(EdgeEdit.masked(text)).map(\.name)) {
                guard let body = StepBack.body(of: owner, in: out), body.file == file else { continue }
                out[file] = body.text
            }
        }
        return out
    }

    // the steps that are off in the code of that part
    public static func off(_ owner: String, in texts: [String: String]) -> [Int] {
        (StepBack.steps(owner, in: texts) ?? []).enumerated().filter(\.element.off).map(\.offset)
    }

    private struct Comment { let from, to: Int }  // what is in it, UTF-16

    private static func comments(_ text: String, _ open: Int, _ close: Int) -> [Comment] {
        guard text.contains(opening) else { return [] }
        let body = text.slice(utf16: open, close)
        return body.matches(of: /\/\* off: (.+?) \*\//.dotMatchesNewlines()).map {
            Comment(from: open + body.utf16Offset(of: $0.1.startIndex), to: open + body.utf16Offset(of: $0.1.endIndex))
        }
    }

    private static func uncovered(_ text: String, _ comments: [Comment]) -> String {
        var units = Array(text.utf16)
        for comment in comments {
            for i in (comment.from - opening.utf16.count)..<comment.from { units[i] = 32 }
            for i in comment.to..<(comment.to + closing.utf16.count) { units[i] = 32 }
        }
        return String(decoding: units, as: UTF16.self)
    }

    // MARK: - kept in the code

    // Comments out the steps that are off, and brings back those that aren't any more. names: of all the steps, as the
    // page shows them, since the code may have changed
    static func keep(_ off: Set<Int>, of owner: String, names: [String], in files: [(path: String, text: String)]) throws -> (edits: [FileEdit], file: String, find: String) {
        guard let body = StepBack.body(of: owner, in: Dictionary(files.map { ($0.path, $0.text) }) { a, _ in a }), body.steps.map(\.name) == names,
              let text = files.first(where: { $0.path == body.file })?.text else { throw ConfigError("The code of \(owner) changed in the meantime, try again") }
        var changes: [FileEdit.Change] = [], first: Int?
        for (k, step) in body.steps.enumerated() where step.off != off.contains(k) {
            guard step.switches else { throw ConfigError("\(step.title) can't be switched off") }
            func change(_ at: Int, _ old: String, _ new: String) { changes.append(.init(at: text.slice(utf16: 0, at).utf8.count, old: old, new: new)) }
            if step.off {
                change(step.from - opening.utf16.count, opening, "")
                change(step.to, closing, "")
            } else {
                let code = text.slice(utf16: step.from, step.to)
                guard !code.contains("/*"), !code.contains("*/") else { throw ConfigError("There is a comment in \(step.title) already, so comment it out in the code") }
                change(step.from, "", opening)
                change(step.to, "", closing)
            }
            first = first ?? step.from
        }
        guard let first else { throw ConfigError("The code is like this already") }
        let edit = FileEdit(file: body.file, text: text, changes: changes)
        let line = text.slice(utf16: 0, first).utf8.count { $0 == 10 }, now = edit.applied(to: text) ?? text
        return ([edit], body.file, now.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)[line].trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func edits(_ off: [Int], of owner: String, names: [String], in files: [(path: String, text: String)]) throws -> (edits: [FileEdit], file: String, find: String) {
        try keep(Set(off), of: owner, names: names, in: files)
    }
}
