import Foundation

// What the code of a part does, one step after the other: `Box(20).fillet(2).cut…` is a box, a rounding and a cut, each with its
// place in the code. Steps in braces, or in a property such as `foot`, are inside the step that uses them. An `if` or a loop is
// one step, whatever it does when it runs. It is read from the text, so it follows typing without a build, and nothing is written.
// Positions are UTF-16 offsets from 0, as the browser counts them
public enum CodeSteps {
    public struct Step: Codable, Sendable, Equatable {
        public let name: String  // as in the code: `fillet`
        public let title: String  // in words: "Round"
        public let kind: String  // for its icon: shape, round, hollow, cut, add, move, look, logic, code
        public let detail: String  // its arguments, or the condition
        public let file: String
        public let from, to: Int
        public let line: Int  // from 1
        public let starts: Bool  // a new solid, not a change to the one before
        public var steps: [Step]
        public var switches = false  // the part can be shown without it, see StepOff
        public var off = false  // it is commented out in the code, by the eye in the list
        public var removes = false  // it can be taken out of the code, see StepMove
        public var moves: [Int]?  // the first and the last place it can go to, among the steps of the body
        public var isSketch = false  // it is flat still: an outline, or a change to one
        public var sketch: StepSketch.Place?  // how it is asked for then
    }

    public struct Part: Codable, Sendable, Equatable {
        public let label: String  // of its layer
        public let owner: String
        public let file: String
        public var steps: [Step]
        public var back = false  // it can be shown as it was after one of them, see StepBack
    }

    // the layers whose code is a struct of the model with a body; the others have no steps to show
    public static func parts(texts: [String: String], layers: [(label: String, file: String?, find: String?)]) -> [Part] {
        let reader = StepReader(texts)
        return layers.compactMap { layer in
            guard let owner = layer.find?.firstMatch(of: /^\s*(?:public\s+)?struct\s+(\w+)/).map({ String($0.1) }), let body = reader.members[owner]?["body"] else { return nil }
            let steps = reader.steps(in: body, seen: [])
            return steps.isEmpty ? nil : Part(label: layer.label, owner: owner, file: body.file, steps: steps)
        }
    }

    // the steps that are flat, wherever they are in the code of the model's structs
    static func sketches(_ texts: [String: String]) -> [Step] {
        let reader = StepReader(texts)
        func all(_ steps: [Step]) -> [Step] { steps.flatMap { ($0.isSketch ? [$0] : []) + all($0.steps) } }
        return reader.members.values.compactMap { $0["body"] }.flatMap { all(reader.steps(in: $0, seen: [])) }
    }

    // letCAD's flat shapes, and what gives a flat one again
    static let flat: Set = ["Outline", "Rectangle", "Circle", "Slot", "Arch", "Text", "Countersink"]
    static let keepsFlat: Set = ["fillet", "chamfer", "adding", "subtracting", "intersecting", "offset", "at", "rotated"]

    // what a call is called in the list, and its icon; the others go by their own name
    static let words: [String: (title: String, kind: String)] = [
        "fillet": ("Round", "round"), "chamfer": ("Chamfer", "round"), "hollow": ("Hollow", "hollow"), "shelled": ("Hollow", "hollow"),
        "cut": ("Cut", "cut"), "subtracting": ("Subtract", "cut"), "intersecting": ("Keep the overlap", "cut"), "hole": ("Hole", "cut"),
        "adding": ("Add", "add"), "extruded": ("Extrude", "add"), "extrude": ("Extrude", "add"), "revolved": ("Revolve", "add"),
        "offset": ("Move", "move"), "at": ("Place", "move"), "rotated": ("Turn", "move"), "mirrored": ("Mirror", "move"),
        "repeated": ("Repeat", "move"), "placed": ("Place", "move"), "scaled": ("Scale", "move"),
        "color": ("Color", "look"), "material": ("Material", "look"), "ghost": ("Reference", "look"), "part": ("Name", "look"),
    ]
}

private struct StepReader {
    struct Member { let owner, name, type, file: String; let open, close: Int }
    private struct File { let raw, units: Units; let clean: String; let lines: [Int] }  // clean, and its units: without comments and texts
    private struct Local { let from, to: Int }
    private struct Call { var args: (Int, Int)?; var closures: [(open: Int, close: Int)] = []; var end: Int }

    private var files: [String: File] = [:]
    private(set) var members: [String: [String: Member]] = [:]  // by struct, then by name

    init(_ texts: [String: String]) {
        for path in texts.keys.sorted() where path.hasSuffix(".swift") {
            let text = texts[path]!, clean = EdgeEdit.masked(text), units = Units(clean)
            files[path] = File(raw: Units(text), units: units, clean: clean, lines: units.u.indices.filter { units.is($0, "\n") })
            let types = EdgeEdit.types(clean).filter { $0.close > $0.open }
            func add(_ name: Substring, _ type: String, _ open: Int) {
                let close = EdgeRules.closing(units, open)
                guard close > open, let owner = types.filter({ $0.open < open && $0.close > close }).max(by: { $0.open < $1.open }) else { return }
                if members[owner.name]?[String(name)] == nil {
                    members[owner.name, default: [:]][String(name)] = Member(owner: owner.name, name: String(name), type: type, file: path, open: open, close: close)
                }
            }
            for m in clean.matches(of: /\bvar\s+(\w+)\s*:\s*([^={}\n]+?)\s*\{/) { add(m.1, String(m.2), clean.utf16Offset(of: m.range.upperBound) - 1) }
            for m in clean.matches(of: /\bfunc\s+(\w+)[^({]*\(/) {
                let close = EdgeRules.closing(units, clean.utf16Offset(of: m.range.upperBound) - 1)
                guard close > 0, let open = (close..<units.count).first(where: { units.is($0, "{") || units.is($0, "}") }), units.is(open, "{"),
                      let arrow = clean.slice(utf16: close + 1, open).firstMatch(of: /->\s*(.+?)\s*$/) else { continue }
                add(m.1, String(arrow.1), open)
            }
        }
    }

    func steps(in member: Member, seen: Set<String>) -> [CodeSteps.Step] {
        let id = "\(member.owner).\(member.name)"
        guard !seen.contains(id), seen.count < 8 else { return [] }
        return block(member.file, member.open, member.close, member.owner, seen.union([id]), [:])
    }

    // MARK: - statements

    private func block(_ path: String, _ open: Int, _ close: Int, _ owner: String, _ seen: Set<String>, _ outer: [String: Local]) -> [CodeSteps.Step] {
        let t = files[path]!.units
        var out: [CodeSteps.Step] = [], locals = outer, i = afterParameters(t, open + 1, close)
        while true {
            while i < close, blank(t, i) || t.is(i, ";") { i += 1 }
            guard i < close else { return out }
            let start = i, first = word(t, i, close)
            switch first {
            case "let", "var":
                let end = statementEnd(t, i, close)
                for piece in EdgeRules.split(t, i + 3, end) {
                    let code = files[path]!.clean.slice(utf16: piece[0], piece[1])
                    guard let m = code.firstMatch(of: /^\s*(\w+)[^=]*=\s*/) else { continue }
                    locals[String(m.1)] = Local(from: piece[0] + code.utf16Offset(of: m.range.upperBound), to: piece[1])
                }
                i = end
            case "if", "for", "while", "switch":
                guard let made = logic(path, i, close, first, owner, seen, locals) else { return out }
                out.append(made.step)
                i = made.end
            case "guard", "func", "struct":
                guard let brace = nextBrace(t, i, close) else { return out }
                i = EdgeRules.closing(t, brace) + 1
            default:
                if first == "return" { i += 6 }
                while i < close, blank(t, i) { i += 1 }
                let end = statementEnd(t, i, close)
                out += expression(path, i, end, owner, seen, locals)
                i = end
            }
            guard i > start else { return out }  // half-typed code
        }
    }

    // an `if` with its `else`, or a loop: one step with what is in its braces
    private func logic(_ path: String, _ from: Int, _ limit: Int, _ name: String, _ owner: String, _ seen: Set<String>, _ locals: [String: Local]) -> (step: CodeSteps.Step, end: Int)? {
        let t = files[path]!.units
        guard let open = nextBrace(t, from, limit) else { return nil }
        let close = EdgeRules.closing(t, open)
        guard close > open, close <= limit else { return nil }
        var inside = name == "switch" ? [] : block(path, open, close, owner, seen, locals), end = close + 1
        var next = end
        while next < limit, blank(t, next) { next += 1 }
        if name == "if", word(t, next, limit) == "else" {
            var at = next + 4
            while at < limit, blank(t, at) { at += 1 }
            if word(t, at, limit) == "if", let more = logic(path, at, limit, "if", owner, seen, locals) {
                inside.append(more.step)
                end = more.end
            } else if t.is(at, "{"), EdgeRules.closing(t, at) > at {
                end = EdgeRules.closing(t, at) + 1
                inside.append(step(path, "else", "Otherwise", "logic", "", next, end, false, block(path, at, end - 1, owner, seen, locals)))
            }
        }
        let title = ["if": "If", "for": "For each", "while": "While", "switch": "Depending on"][name]!
        return (step(path, name, title, "logic", brief(path, from + name.count, open), from, end, true, inside), end)
    }

    // MARK: - `Box(20).fillet(2)`

    private func expression(_ path: String, _ from: Int, _ limit: Int, _ owner: String, _ seen: Set<String>, _ locals: [String: Local]) -> [CodeSteps.Step] {
        let t = files[path]!.units
        var last = limit
        while last > from, blank(t, last - 1) { last -= 1 }
        guard last > from else { return [] }
        let whole = [step(path, "", "Code", "code", brief(path, from, last), from, last, true, [])]

        // its start: `Box`, `foot`, `Outline.regular` or `servo.horn`, up to the first call that changes it
        var i = from, names: [String] = []
        while true {
            let name = word(t, i, last)
            guard !name.isEmpty else { return whole }
            let after = i + name.utf16.count
            let isCall = called(t, after, last)
            if !names.isEmpty, isCall, names.count > 1 || names[0].first?.isUppercase != true { i -= 1; break }  // back to the dot
            names.append(name)
            i = after
            if isCall || !t.is(i, ".") { break }
            i += 1
        }
        guard names[0].first?.isNumber != true else { return whole }
        let made = call(t, i, last), name = names.joined(separator: ".")
        i = made.end
        var inside = made.closures.flatMap { block(path, $0.open, $0.close, owner, seen, locals) }
        let isOwn = members[name]?["body"] != nil, isFlat = CodeSteps.flat.contains(names[0]) && members[names[0]] == nil
        if inside.isEmpty { inside = named(name, path, owner, seen, locals) }
        if !isOwn { inside = references(made, path, owner, seen, locals) + inside }
        var out = [step(path, name, name, "shape", made.args.map { brief(path, $0.0, $0.1) } ?? "", from, made.end, true, inside)]
        // a name stands for what it ends with
        var flat = isFlat || (!isOwn && names.last?.first?.isUppercase == false && inside.last?.isSketch == true)
        out[0].isSketch = flat
        i = afterMark(t, i, last)

        while true {
            var dot = i
            while dot < last, blank(t, dot) { dot += 1 }
            guard dot < last else { return out }
            let name = t.is(dot, ".") ? word(t, dot + 1, last) : ""
            guard !name.isEmpty else { return whole }  // an operator: not one solid after the other
            let made = call(t, dot + 1 + name.utf16.count, last)
            let (title, kind) = CodeSteps.words[name] ?? (name, "code")
            let inside = references(made, path, owner, seen, locals) + made.closures.flatMap { block(path, $0.open, $0.close, owner, seen, locals) }
            out.append(step(path, name, title, kind, made.args.map { brief(path, $0.0, $0.1) } ?? "", dot, made.end, false, inside))
            flat = flat && CodeSteps.keepsFlat.contains(name)
            out[out.count - 1].isSketch = flat
            i = afterMark(t, made.end, last)
        }
    }

    // the compiled copy has a call after each flat step, see StepSketch
    private func afterMark(_ t: Units, _ i: Int, _ limit: Int) -> Int {
        guard t.is(i, "."), word(t, i + 1, limit) == StepSketch.mark else { return i }
        return EdgeRules.closing(t, i + 1 + StepSketch.mark.utf16.count) + 1
    }

    // what a name of the model stands for: a `let` above, a property or function of the struct, or another struct
    private func named(_ name: String, _ path: String, _ owner: String, _ seen: Set<String>, _ locals: [String: Local]) -> [CodeSteps.Step] {
        if let local = locals[name] {
            let id = "\(path):\(local.from)"
            return seen.contains(id) ? [] : expression(path, local.from, local.to, owner, seen.union([id]), locals.filter { $0.key != name })
        }
        if let member = members[owner]?[name], isShape(member.type) { return steps(in: member, seen: seen) }
        // `shell.outline`, when only one struct has it
        let parts = name.split(separator: ".")
        if parts.count == 2, parts[0].first?.isUppercase == false {
            let same = members.values.compactMap { $0[String(parts[1])] }.filter { isShape($0.type) }
            if same.count == 1 { return steps(in: same[0], seen: seen) }
        }
        return members[name]?["body"].map { steps(in: $0, seen: seen) } ?? []
    }

    // an outline or a solid given by its name, as in `Revolved(halfSection)`
    private func references(_ call: Call, _ path: String, _ owner: String, _ seen: Set<String>, _ locals: [String: Local]) -> [CodeSteps.Step] {
        guard let args = call.args else { return [] }
        let file = files[path]!
        return EdgeRules.split(file.units, args.0, args.1).flatMap { arg -> [CodeSteps.Step] in
            let code = file.clean.slice(utf16: arg[0], arg[1])
            // written there, as in `Revolved(Outline(…))`
            if let m = code.prefixMatch(of: /\s*(?:\w+\s*:\s*)?(\w+)\s*[.({]/), CodeSteps.flat.contains(String(m.1)) {
                let made = expression(path, arg[0] + code.utf16Offset(of: m.1.startIndex), arg[1], owner, seen, locals)
                return made.allSatisfy(\.isSketch) ? made : []
            }
            guard let m = code.wholeMatch(of: /\s*(?:\w+\s*:\s*)?((\w+)(?:\(.*\))?)\s*/.dotMatchesNewlines()) else { return [] }
            let name = String(m.2)
            if let local = locals[name] {
                let head = word(file.units, local.from, local.to)
                guard ["Outline", "Rectangle", "Circle", "Slot", "Polygon", "Sketch"].contains(head) else { return [] }
            } else {
                guard let member = members[owner]?[name], isShape(member.type) else { return [] }
            }
            let inside = named(name, path, owner, seen, locals)
            let from = arg[0] + code.utf16Offset(of: m.1.startIndex)
            var made = step(path, name, name, "shape", "", from, from + m.1.utf16.count, true, inside)
            made.isSketch = inside.last?.isSketch == true
            return inside.isEmpty ? [] : [made]
        }
    }

    private func isShape(_ type: String) -> Bool {
        let name = type.replacing(/^some\s+/, with: "")
        return ["Solid", "Assembly", "Profile", "Outline", "Loft", "Group", "Modified", "Sketch"].contains(name) || members[name]?["body"] != nil
    }

    // MARK: - reading

    private func step(_ path: String, _ name: String, _ title: String, _ kind: String, _ detail: String, _ from: Int, _ to: Int, _ starts: Bool, _ steps: [CodeSteps.Step]) -> CodeSteps.Step {
        .init(name: name, title: title, kind: kind, detail: detail, file: path, from: from, to: to,
              line: files[path]!.lines.count { $0 < from } + 1, starts: starts, steps: steps)
    }

    // the code on one line, without its comments
    private func brief(_ path: String, _ from: Int, _ to: Int) -> String {
        let file = files[path]!
        // in the clean code a comment is blank, and so is a text, which is kept
        var units: [UInt16] = [], inText = false
        for i in from..<max(from, to) {
            if file.units.is(i, "\"") { inText.toggle() }
            units.append(inText ? file.raw[i] : file.units[i])
        }
        return String(decoding: units, as: UTF16.self).replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
    }

    private func blank(_ t: Units, _ i: Int) -> Bool { t.is(i, " ") || t.is(i, "\t") || t.is(i, "\n") || t.is(i, "\r") }
    private func isWord(_ t: Units, _ i: Int) -> Bool { t.at(i).map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false }
    private func word(_ t: Units, _ from: Int, _ limit: Int) -> String {
        var i = from
        while i < limit, isWord(t, i) { i += 1 }
        return i > from ? String(decoding: t.u[from..<i], as: UTF16.self) : ""
    }
    private func called(_ t: Units, _ from: Int, _ limit: Int) -> Bool {
        var i = from
        while i < limit, t.is(i, " ") { i += 1 }
        return i < limit && (t.is(i, "{") || (i == from && t.is(i, "(")))
    }

    // `(…)`, then `{ … }`, with more of them after a label
    private func call(_ t: Units, _ from: Int, _ limit: Int) -> Call {
        var out = Call(end: from)
        if t.is(from, "("), from < limit {
            let close = EdgeRules.closing(t, from)
            guard close > from, close < limit else { return Call(end: limit) }
            out.args = (from + 1, close)
            out.end = close + 1
        }
        while true {
            var i = out.end
            while i < limit, t.is(i, " ") { i += 1 }
            let label = out.closures.isEmpty ? "" : word(t, i, limit)
            if !label.isEmpty {
                i += label.utf16.count
                guard t.is(i, ":") else { return out }
                i += 1
                while i < limit, t.is(i, " ") { i += 1 }
            }
            guard i < limit, t.is(i, "{") else { return out }
            let close = EdgeRules.closing(t, i)
            guard close > i, close < limit else { return out }
            out.closures.append((i, close))
            out.end = close + 1
        }
    }

    private func nextBrace(_ t: Units, _ from: Int, _ limit: Int) -> Int? {
        var i = from
        while i < limit {
            if t.is(i, "{") { return EdgeRules.closing(t, i) > i ? i : nil }
            if t.is(i, "(") || t.is(i, "[") { i = max(i, EdgeRules.closing(t, i)) }
            i += 1
        }
        return nil
    }

    // past `i in` at the start of a closure
    private func afterParameters(_ t: Units, _ from: Int, _ limit: Int) -> Int {
        var i = from
        while i < limit, !t.is(i, "\n") {
            let name = word(t, i, limit)
            if name == "in" { return i + 2 }
            if !name.isEmpty { i += name.utf16.count } else if t.is(i, " ") || t.is(i, ",") { i += 1 } else { break }
        }
        return from
    }

    // the end of its line, or of the last one that goes on with it
    private func statementEnd(_ t: Units, _ from: Int, _ limit: Int) -> Int {
        func joins(_ i: Int) -> Bool { ["+", "-", "*", "/", "?", ":", "&", "|", "=", ",", "<", ">"].contains { t.is(i, $0) } }
        var i = from, last = from
        while i < limit {
            if t.is(i, "(") || t.is(i, "[") || t.is(i, "{") {
                let close = EdgeRules.closing(t, i)
                guard close > i, close < limit else { return limit }
                i = close
            } else if t.is(i, ";") {
                return i
            } else if t.is(i, "\n") {
                var next = i
                while next < limit, blank(t, next) { next += 1 }
                if next >= limit || !(t.is(next, ".") || joins(next) || joins(last)) { return i }
                i = next
                continue
            }
            if !blank(t, i) { last = i }
            i += 1
        }
        return limit
    }
}
