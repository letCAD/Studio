import Foundation

// Takes a step out of a part's body, or puts it elsewhere in its chain: `.fillet(3)` before `.hollow(wall: 2)`. A step on
// lines of its own goes with them, so with the comment beside it and those right above. The rest of the file stays as it is
public enum StepMove {
    public struct Asked: Codable, Equatable, Sendable {
        public let owner: String
        public let from, to: Int  // its place and the new one, in the body, from 0
        public let names: [String]  // of all the steps, as the page shows them, since the code may have changed

        public init(owner: String, from: Int, to: Int, names: [String]) { (self.owner, self.from, self.to, self.names) = (owner, from, to, names) }
    }
    public typealias Written = (edits: [FileEdit], file: String, find: String)

    // Which steps can go, and where to. The first shape of a solid stays, and so does what makes the solid of a sketch:
    // the steps before it are flat, and those after it aren't, so none can pass it
    static func marked(_ steps: [CodeSteps.Step]) -> [CodeSteps.Step] {
        var steps = steps
        func isFixed(_ i: Int) -> Bool {
            steps[i].starts || steps[i].name.isEmpty || (steps[i - 1].isSketch && !steps[i].isSketch)
                || (["extruded", "extrude", "revolved"].contains(steps[i].name) && !steps[i].detail.hasPrefix("onFace"))  // that one pulls a face of a solid
        }
        let fixed = steps.indices.map(isFixed)
        for i in steps.indices {
            if fixed[i] {
                steps[i].removes = steps[i].kind == "logic" && steps.count { $0.starts } > 1
                continue
            }
            steps[i].removes = true
            let first = fixed[..<i].lastIndex(of: true)! + 1, last = (fixed[i...].firstIndex(of: true) ?? steps.count) - 1
            if last > first { steps[i].moves = [first, last] }
        }
        return steps
    }

    // the steps in their new order, by their old places
    static func order(_ count: Int, _ from: Int, _ to: Int) -> [Int] {
        var order = Array(0..<count)
        order.insert(order.remove(at: from), at: to)
        return order
    }

    // MARK: - what is asked for

    public static func remove(_ step: Int, of owner: String, names: [String], in files: [(path: String, text: String)]) throws -> Written {
        let code = try Code(owner, names, files)
        guard code.steps.indices.contains(step), code.steps[step].removes else { throw ConfigError("The solid is made with this step, so it can't go alone") }
        let lines = code.lines(step), gone = lines ?? code.extent(step)
        return try code.written([(gone, "")], order: code.steps.indices.filter { $0 != step }, shown: max(0, step - 1))
    }

    public static func move(_ asked: Asked, in files: [(path: String, text: String)]) throws -> Written {
        let code = try Code(asked.owner, asked.names, files), from = asked.from, to = asked.to
        guard code.steps.indices.contains(from), let range = code.steps[from].moves, range[0]...range[1] ~= to else { throw ConfigError("This step can't go there") }
        guard from != to else { throw ConfigError("The code is like this already") }
        let order = order(code.steps.count, from, to), before = order[to - 1]
        let after = to + 1 < order.count && !code.steps[order[to + 1]].starts ? order[to + 1] : nil
        let step = code.extent(from), lines = code.lines(from)

        // on a line of its own when those beside it are
        if code.endsLine(before), after.map(code.startsLine) ?? code.startsLine(before) {
            let indent = code.indent(after ?? before), at = code.lineEnd(code.extent(before).upperBound) + 1
            let moved = lines.map { code.text($0) } ?? String(repeating: " ", count: code.indent(from)) + code.text(step) + code.newline
            return try code.written([(lines ?? step, ""), (at..<at, code.indented(moved, by: indent - code.indent(from)))], order: order, shown: to)
        }
        // between two on one line; a comment stays where it was
        let at = code.extent(before).upperBound
        let hasComment = lines.map { code.hasText($0.lowerBound..<step.lowerBound) || code.hasText(step.upperBound..<$0.upperBound) } ?? true
        return try code.written([(hasComment ? step : lines!, ""), (at..<at, code.text(step))], order: order, shown: to)
    }

    // the texts of the model with the step moved, to look at before the code is changed
    public static func moved(_ asked: Asked, in texts: [String: String]) throws -> [String: String] {
        let made = try move(asked, in: texts.filter { $0.key.hasSuffix(".swift") }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
        guard let text = texts[made.file], let now = made.edits[0].applied(to: text) else { throw changed(asked.owner) }
        return texts.merging([made.file: now]) { $1 }
    }

    private static func changed(_ owner: String) -> ConfigError { ConfigError("The code of \(owner) changed in the meantime, try again") }

    // MARK: - the code of one body. Places are UTF-16

    private struct Code {
        let body: StepBack.Body
        let raw: Units
        let clean: Units  // without comments and texts, and with the steps that are off
        let text: String
        var steps: [CodeSteps.Step] { body.steps }
        var newline: String { text.contains("\r\n") ? "\r\n" : "\n" }

        init(_ owner: String, _ names: [String], _ files: [(path: String, text: String)]) throws {
            guard let body = StepBack.body(of: owner, in: Dictionary(files.map { ($0.path, $0.text) }) { a, _ in a }), body.steps.map(\.name) == names,
                  let text = files.first(where: { $0.path == body.file })?.text else { throw changed(owner) }
            (self.body, self.text, raw, clean) = (body, text, Units(text), Units(EdgeEdit.masked(body.text)))
        }

        func text(_ range: Range<Int>) -> String { text.slice(utf16: range.lowerBound, range.upperBound) }
        private func blank(_ units: Units, _ i: Int) -> Bool { units.is(i, " ") || units.is(i, "\t") || units.is(i, "\r") || units.is(i, "\n") }
        func hasText(_ range: Range<Int>) -> Bool { !range.allSatisfy { blank(raw, $0) } }

        // with the comment around it when it is off
        func extent(_ k: Int) -> Range<Int> {
            let step = steps[k]
            return step.off ? (step.from - StepOff.opening.utf16.count)..<(step.to + StepOff.closing.utf16.count) : step.from..<step.to
        }
        func lineStart(_ i: Int) -> Int { var i = i; while i > 0, !raw.is(i - 1, "\n") { i -= 1 }; return i }
        func lineEnd(_ i: Int) -> Int { var i = i; while i < raw.count, !raw.is(i, "\n") { i += 1 }; return i }
        func startsLine(_ k: Int) -> Bool { let at = extent(k).lowerBound; return (lineStart(at)..<at).allSatisfy { blank(clean, $0) } }
        func endsLine(_ k: Int) -> Bool { let at = extent(k).upperBound; return (at..<lineEnd(at)).allSatisfy { blank(clean, $0) } }
        func indent(_ k: Int) -> Int { let at = extent(k).lowerBound; return (lineStart(at)..<at).prefix { raw.is($0, " ") || raw.is($0, "\t") }.count }

        // its lines, with the comments right above it; nil when it shares one
        func lines(_ k: Int) -> Range<Int>? {
            guard k > 0, startsLine(k), endsLine(k) else { return nil }
            let first = lineEnd(extent(k - 1).upperBound) + 1, end = lineEnd(extent(k).upperBound)
            var from = lineStart(extent(k).lowerBound)
            while from > first {
                let above = lineStart(from - 1)
                guard above >= first, hasText(above..<from), (above..<from).allSatisfy({ blank(clean, $0) }) else { break }
                from = above
            }
            return from..<min(end + 1, raw.count)
        }

        // each line further in, or out
        func indented(_ code: String, by more: Int) -> String {
            guard more != 0 else { return code }
            return code.split(separator: "\n", omittingEmptySubsequences: false).map { line in
                guard line.contains(where: { !$0.isWhitespace }) else { return String(line) }
                return more > 0 ? String(repeating: " ", count: more) + line : String(line.dropFirst(min(-more, line.prefix { $0 == " " }.count)))
            }.joined(separator: "\n")
        }

        // Only when the steps are the same ones, in that order: a comment over several lines can be in the way
        func written(_ changes: [(Range<Int>, String)], order: [Int], shown: Int) throws -> Written {
            let edit = FileEdit(file: body.file, text: text, changes: changes.map {
                .init(at: text(0..<$0.0.lowerBound).utf8.count, old: text($0.0), new: $0.1)
            })
            func code(_ text: String, _ steps: [CodeSteps.Step]) -> [String] {
                steps.map { "\($0.off) \(text.slice(utf16: $0.from, $0.to).filter { !$0.isWhitespace })" }
            }
            guard let now = edit.applied(to: text), let new = StepBack.body(of: body.owner, in: [body.file: now]) else { throw Self.unclear }
            let was = code(body.text, steps)
            // the rest of the code is all there too
            func letters(_ text: String) -> [UInt16] { text.utf16.filter { $0 > 32 }.sorted() }
            guard code(new.text, new.steps) == order.map({ was[$0] }), order.count < steps.count || letters(now) == letters(text) else { throw Self.unclear }
            let line = now.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)[new.steps[shown].line - 1]
            return ([edit], body.file, line.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        static let unclear = ConfigError("The comments around this step are in the way, change it in the code")
    }
}
