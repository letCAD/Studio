import Foundation

// A chamfer, a rounding or a hollow made by clicking the model: the call goes at the end of the body of the struct that makes the part.
// For that the body has to be one solid with its modifiers, `Box(20).cut…`, which is read from the text here, as the server
// has no Swift parser. What isn't surely that is left alone
public struct EdgeEdit {
    struct Chain {
        let owner: String
        let open, start, end, close: Int  // the body's braces and what is between them, UTF-16
        let links: [(name: String, dot: Int)]
    }

    // the name a body's end goes by for letCAD's Picking, see marking
    public static func place(_ owner: String) -> String { "code2cad-\(owner)" }

    // The code with each such body ending in a chamfer of 0 mm, which does nothing but lets Picking say which edges are there
    // at that step. Only for the copy that is compiled; nothing else moves on its line
    static func marking(_ text: String) -> String {
        guard text.contains(letCADImport) else { return text }
        var units = Array(text.utf16)
        for chain in chains(text).sorted(by: { $0.end > $1.end }) {
            units.insert(contentsOf: ".chamfer(0, file: \"\(place(chain.owner))\", line: 1)".utf16, at: chain.end)
        }
        return String(decoding: units, as: UTF16.self)
    }

    // the calls it writes: what comes before the size and the rule, what the size is called when it's a variable, and the
    // least its slider goes to. 0 is no chamfer or rounding for letCAD, but a wall has to be there
    struct Step { let size, rule, name: String; let least: Double }
    static let steps = ["chamfer": Step(size: "", rule: "edges: ", name: "chamfer", least: 0),
                        "fillet": Step(size: "", rule: "edges: ", name: "rounding", least: 0),
                        "hollow": Step(size: "wall: ", rule: "open: ", name: "wall", least: 0.8)]

    public static var words: [String] { steps.keys.sorted() }

    // Adds `.chamfer(1, edges: .top)` to the body of the struct that makes a part or, with a name to give its size,
    // `.chamfer(chamfer, edges: .top)` and `var chamfer = 1  // 0...5` with the struct's other sizes. At the end, or after a step
    public static func edits(_ word: String, _ size: Double, rule: String?, named: Bool, below limit: Double?, to owner: String, after place: StepEdit.Place? = nil, in files: [(path: String, text: String)]) throws -> (edits: [FileEdit], file: String, call: String) {
        let number = size == size.rounded() ? "\(Int(size))" : "\((size * 1000).rounded() / 1000)"
        guard let step = steps[word] else { throw ConfigError("There is no .\(word)") }
        let isHollow = try place.map { try StepEdit.steps(owner, to: $0, in: files).body.steps.contains(where: StepEdit.isHollow) }
            ?? files.contains { chains($0.text).contains { $0.owner == owner && $0.links.contains { $0.name == "hollow" } } }
        if word == "hollow", isHollow {
            throw ConfigError("\(owner) is hollow already: change its wall, or the .hollow in its code")
        }
        let name = named ? free(step.name, in: owner, files) : nil
        let call = ".\(word)(\(step.size)\(name ?? number)\(rule.map { ", \(step.rule)\($0)" } ?? ""))"
        guard let body = try place.map({ try StepEdit.add(call, to: owner, after: $0, in: files) }) ?? add(call, to: owner, in: files) else { throw ConfigError("The body of \(owner) isn't one solid with its modifiers, change it in the code") }
        var changes = [body.file: [body.change]]
        if let name {
            guard let variable = declare(name, number, range(size, step.least, limit), in: owner, files) else { throw ConfigError("There is no clear place for a size in \(owner). Untick Variable to write the number itself") }
            changes[variable.file, default: []].append(variable.change)
        }
        return (files.compactMap { file in changes[file.path].map { FileEdit(file: file.path, text: file.text, changes: $0) } }, body.file, call)
    }

    // a slider's range around the size, `0...10`, that stays below what fits, when that is known
    static func range(_ size: Double, _ least: Double, _ limit: Double?) -> String {
        func text(_ v: Double) -> String { v == v.rounded() ? "\(Int(v))" : "\((v * 1000).rounded() / 1000)" }
        var most = size <= 1 ? 5 : size <= 5 ? 10 : (size / 5).rounded(.up) * 10
        if least > 0 { most = max(most, 10) }
        if let limit, limit <= most { most = max((limit * 2 - 0.01).rounded(.down) / 2, size) }
        return "\(text(size > least && most > least ? least : min(size, most) / 2))...\(text(most))"
    }

    // the name, or with a number after it, that nothing in the struct goes by
    static func free(_ base: String, in owner: String, _ files: [(path: String, text: String)]) -> String {
        var used = Set<String>()
        for file in files {
            let clean = masked(file.text)
            for type in types(clean) where type.name == owner && type.close > type.open {
                used.formUnion(clean.slice(utf16: type.open, type.close).matches(of: /\w+/).map { String($0.0) })
            }
        }
        return (1...).lazy.map { $0 == 1 ? base : "\(base)\($0)" }.first { !used.contains($0) }!
    }

    // a line of its own after the struct's last size, else after its colour and constants, else at its top. It has a
    // value, so calls such as `Cup(radius: 17)` go on without it. Without a range it is a `let`, after the constants first
    static func declare(_ name: String, _ number: String, _ range: String?, whole isWhole: Bool = false, in owner: String, _ files: [(path: String, text: String)]) -> (file: String, change: FileEdit.Change)? {
        let found = files.flatMap { file in types(masked(file.text)).filter { $0.name == owner && $0.isStruct && $0.close > $0.open }.map { (file, $0) } }
        guard found.count == 1 else { return nil }
        let (file, type) = found[0], end = file.text.contains("\r\n") ? "\r\n" : "\n"
        let lines = file.text.components(separatedBy: "\n"), scan = scanSizes([file.path: file.text])
        func line(_ at: Int) -> Int { file.text.utf16.prefix(at).count { $0 == 10 } }
        let top = line(type.open), inside = top + 1..<max(top + 1, line(type.close))
        let whole = file.text.contains(letCADImport)
        let code = "\(range == nil ? "let" : "var") \(name)\(isWhole ? ": Int" : "") = \(whole || isWhole || number.contains(".") ? number : number + ".0")\(range.map { "  // \($0)" } ?? "")"
        func after(_ i: Int, _ new: [String]) -> (String, FileEdit.Change) {
            var at = lines[...i].reduce(0) { $0 + $1.utf8.count + 1 } - 1
            if lines[i].utf8.last == 13 { at -= 1 }
            return (file.path, .init(at: at, old: "", new: new.map { end + $0 }.joined()))
        }
        func indent(_ line: String) -> String { String(line.prefix { $0 == " " || $0 == "\t" }) }

        let sizes = scan.marks.filter { $0.owner == owner && !$0.advanced }.map(\.line)
        let others = scan.constants.filter { $0.group == owner }.map(\.line) + scan.colors.filter { $0.isProperty(of: owner) }.map(\.line)
            + inside.filter { lines[$0].contains(/^\s*(?:let|var)\s+material\b[^{]*$/) }
        let places = [sizes, others].map { $0.filter(inside.contains).max() }
        if let last = range == nil ? places[1] ?? places[0] : places[0] ?? places[1] { return after(last, [indent(lines[last]) + code]) }
        // the brace ends its line
        guard !inside.isEmpty, masked(file.text).components(separatedBy: "\n")[top].trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("{") else { return nil }
        let new = indent(lines[top]) + "    " + code
        return after(top, lines[top + 1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? ["", new] : [new, ""])
    }

    // the call goes before the colour and the material at the end
    static func add(_ call: String, to owner: String, in files: [(path: String, text: String)]) -> (file: String, change: FileEdit.Change)? {
        let found = files.flatMap { file in chains(file.text).filter { $0.owner == owner }.map { (file, $0) } }
        guard found.count == 1 else { return nil }
        let (file, chain) = found[0], units = Units(masked(file.text))
        func blank(_ i: Int) -> Bool { units.is(i, " ") || units.is(i, "\t") || units.is(i, "\n") || units.is(i, "\r") }
        func lineStart(_ i: Int) -> Int { var i = i; while i > 0, !units.is(i - 1, "\n") { i -= 1 }; return i }
        func indent(_ i: Int) -> String {
            let from = lineStart(i)
            var to = from
            while to < i, units.is(to, " ") || units.is(to, "\t") { to += 1 }
            return file.text.slice(utf16: from, to)
        }
        func startsLine(_ i: Int) -> Bool { (lineStart(i)..<i).allSatisfy(blank) }

        var links = chain.links[...], at = chain.end
        while let last = links.last, ["color", "material"].contains(last.name) { at = last.dot; links.removeLast() }
        while at > chain.start, blank(at - 1) { at -= 1 }  // after what is before it
        var next = at
        while next < chain.close, blank(next), !units.is(next, "\n") { next += 1 }
        let ownLine = units.is(next, "\n") && startsLine(chain.start)
        var new = call
        if ownLine {
            // over the end of the line, so a comment there stays with its call
            at = next > at && units.is(next - 1, "\r") ? next - 1 : next
            let before = chain.links.first { startsLine($0.dot) }.map { indent($0.dot) }
                ?? (lineStart(chain.end) == lineStart(chain.start) ? indent(chain.start) + "    " : indent(chain.end))  // level with a `}`
            new = (file.text.contains("\r\n") ? "\r\n" : "\n") + before + call
        }
        let bytes = file.text.slice(utf16: 0, at).utf8.count
        return (file.path, .init(at: bytes, old: "", new: new))
    }

    static func types(_ clean: String) -> [(name: String, isStruct: Bool, open: Int, close: Int)] {
        let units = Units(clean)
        return clean.matches(of: /\b(struct|extension)\s+(\w+)[^{}]*\{/).map { found in
            let open = clean.utf16Offset(of: found.range.upperBound) - 1
            return (String(found.2), found.1 == "struct", open, EdgeRules.closing(units, open))
        }
    }

    static func chains(_ text: String) -> [Chain] {
        let clean = masked(text), units = Units(clean)
        let types = types(clean)
        return clean.matches(of: /\bvar\s+body\s*:\s*some\s+Solid\s*\{/).compactMap { found in
            let open = clean.utf16Offset(of: found.range.upperBound) - 1, close = EdgeRules.closing(units, open)
            guard close > open, let owner = types.filter({ $0.open < open && $0.close > close }).max(by: { $0.open < $1.open }) else { return nil }
            return chain(units, owner.name, open, close)
        }
    }

    // nil when it isn't one expression: several solids, an `if`, a `let`, an operator
    private static func chain(_ t: Units, _ owner: String, _ open: Int, _ close: Int) -> Chain? {
        func blank(_ i: Int) -> Bool { t.is(i, " ") || t.is(i, "\t") || t.is(i, "\n") || t.is(i, "\r") }
        func isWord(_ i: Int) -> Bool { t.at(i).map { $0.isLetter || $0.isNumber || $0 == "_" } ?? false }
        var start = open + 1, end = close
        while start < close, blank(start) { start += 1 }
        while end > start, blank(end - 1) { end -= 1 }
        guard start < end, isWord(start) else { return nil }
        var links: [(String, Int)] = [], i = start
        while i < end {
            if t.is(i, "(") || t.is(i, "[") || t.is(i, "{") {
                i = EdgeRules.closing(t, i) + 1
                guard i > 0, i <= end else { return nil }
                if i < end, isWord(i) { return nil }
            } else if blank(i) {
                var line = false
                while i < end, blank(i) { line = line || t.is(i, "\n"); i += 1 }
                guard t.is(i, ".") || (!line && t.is(i, "{")) else { return nil }
            } else if t.is(i, ".") {
                var to = i + 1
                while to < end, isWord(to) { to += 1 }
                guard to > i + 1 else { return nil }
                links.append((String(decoding: t.u[(i + 1)..<to], as: UTF16.self), i))
                i = to
            } else {
                guard isWord(i) || t.is(i, "<") || t.is(i, ">") || t.is(i, ",") else { return nil }
                i += 1
            }
        }
        return Chain(owner: owner, open: open, start: start, end: end, close: close, links: links)
    }

    // the same length, with spaces for comments and for what is in texts
    static func masked(_ text: String) -> String {
        var units = Array(text.utf16), i = 0
        let t = Units(text)
        func hide(_ from: Int, _ to: Int) { for k in from..<min(to, units.count) where !t.is(k, "\n") && !t.is(k, "\r") { units[k] = 32 } }
        while i < t.count {
            let from = i
            if t.is(i, "/"), t.is(i + 1, "/") {
                while i < t.count, !t.is(i, "\n") { i += 1 }
                hide(from, i)
            } else if t.is(i, "/"), t.is(i + 1, "*") {
                i += 2
                while i < t.count, !(t.is(i, "*") && t.is(i + 1, "/")) { i += 1 }
                i += 2
                hide(from, i)
            } else if t.is(i, "\"") {
                let long = t.is(i + 1, "\"") && t.is(i + 2, "\"")
                i += long ? 3 : 1
                while i < t.count, long ? !(t.is(i, "\"") && t.is(i + 1, "\"") && t.is(i + 2, "\"")) : !t.is(i, "\"") && !t.is(i, "\n") { i += t.is(i, "\\") ? 2 : 1 }
                hide(from + 1, i)
                if long { hide(i, i + 2) }  // one quote is left at each end
                i += long ? 3 : 1
            } else {
                i += 1
            }
        }
        return String(decoding: units, as: UTF16.self)
    }
}
