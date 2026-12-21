import Foundation

// Completion of Swift and the Shapes library in the viewers' code editors: the library's public names read from its
// sources, the words of the model's own files, and what fits where the caret is. The editors only show the list.
public enum Completion {
    public struct Symbol: Codable, Sendable, Equatable {
        public let name: String
        public let kind: String  // struct, class, enum, protocol, init, method, static, property, case, keyword or word
        public let insert: String  // with `${placeholder}`s, Tab goes from one to the next
        public let shown: String
        public let detail: String  // the type it belongs to
    }

    public struct Symbols: Sendable {
        public var globals: [Symbol] = []
        public var members: [Symbol] = []
        public init(globals: [Symbol] = [], members: [Symbol] = []) { (self.globals, self.members) = (globals, members) }
    }

    public struct Answer: Codable, Sendable, Equatable {
        public let from: Int  // where the word being typed starts, UTF-16 from 0
        public let entries: [Symbol]
    }

    static let keywords = "import struct class enum extension protocol func init let var return if else guard for in where while switch case default try throw throws do catch self Self nil true false private public static typealias continue break some any inout mutating".split(separator: " ").map(String.init)

    // the public names of the Shapes library, from its sources
    public static func symbols(_ sources: [String]) -> Symbols {
        var out = Symbols()
        struct Owner { var type: String?, name: String = "", isPublic = false }
        func add(_ global: Bool, _ name: String, _ kind: String, _ insert: String? = nil, _ shown: String? = nil, _ detail: String = "") {
            let symbol = Symbol(name: name, kind: kind, insert: insert ?? name, shown: shown ?? name, detail: detail)
            if global { out.globals.append(symbol) } else { out.members.append(symbol) }
        }
        func variants(_ global: Bool, _ owner: String?, _ name: String, _ kind: String, _ ps: [Param], _ detail: String) {
            let full = call(name, ps)
            let required = ps.filter { !$0.optional }
            add(global, owner ?? name, kind, full.insert, full.shown, detail)
            if required.count < ps.count, !required.isEmpty {
                let short = call(name, required)
                add(global, owner ?? name, kind, short.insert, short.shown, detail)
            }
        }
        for text in sources {
            let clean = strip(text)
            var stack: [Owner] = []
            var pending: Owner?
            for m in clean.matches(of: scan) {
                let owner = stack.last.flatMap { $0.type != nil ? $0 : nil }
                if m.0 == "{" { stack.append(pending ?? Owner()); pending = nil; continue }
                if m.0 == "}" { _ = stack.popLast(); continue }
                if let type = m.2, let name = m.3 {
                    pending = Owner(type: String(type), name: String(name), isPublic: m.1 != nil || type == "extension")
                    if m.1 != nil, owner == nil, type != "extension" { add(true, String(name), type == "protocol" ? "protocol" : String(type)) }
                    continue
                }
                let open = clean.index(before: m.range.upperBound)
                if let name = m.5 {
                    pending = Owner()
                    guard let owner, !name.hasPrefix("build") else { continue }
                    let ps = params(between(clean, open))
                    variants(false, nil, String(name), m.4 != nil ? "static" : "method", ps, owner.name)
                } else if m.0.hasPrefix("public"), m.0.firstMatch(of: /\binit\s*\($/.wordBoundaryKind(.simple)) != nil {
                    pending = Owner()
                    guard let owner, owner.type != "protocol", !(owner.type == "extension" && owner.name.first?.isUppercase != true) else { continue }
                    let ps = params(between(clean, open))
                    if ps.isEmpty || ps.contains(where: { $0.label.hasSuffix("Literal") }) { continue }
                    variants(true, owner.name, owner.name, "init", ps, "")
                } else if let names = m.7 {
                    guard let owner else { continue }
                    for name in names.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !name.isEmpty && name != "description" {
                        add(false, name, m.6 != nil ? "static" : "property", name, name, owner.name)
                    }
                } else if let cases = m.8, let owner, owner.type == "enum", owner.isPublic {
                    for item in splitTop(String(cases)) {
                        guard let found = item.firstMatch(of: /^([A-Za-z_]\w*)\s*(?:\((.*)\))?/) else { continue }
                        let name = String(found.1)
                        guard let assoc = found.2 else { add(false, name, "case", name, name, owner.name); continue }
                        let ps = splitTop(String(assoc)).enumerated().map { i, a -> Param in
                            let pair = a.contains(":") ? a.split(separator: ":", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) } : ["_", a.trimmingCharacters(in: .whitespaces)]
                            let label = pair[0]
                            return Param(label: label, name: label == "_" ? "value\(i > 0 ? String(i + 1) : "")" : label, type: pair.count > 1 ? pair[1] : "", optional: false, closure: false)
                        }
                        let c = call(name, ps)
                        add(false, name, "case", c.insert, c.shown, owner.name)
                    }
                }
            }
        }
        return out
    }

    // what fits at the caret: nil when nothing should be offered, as in a comment or a string
    // texts: the file being typed first, then the model's other files
    public static func suggest(_ text: String, caret: Int, texts: [String], symbols: Symbols) -> Answer? {
        let lineStart = text.slice(utf16: 0, caret).lastIndex(of: "\n").map { text.utf16Offset(of: text.index(after: $0)) } ?? 0
        let line = text.slice(utf16: lineStart, caret)
        let cleaned = strip(line)
        if (!line.isEmpty && cleaned.last != line.last) || cleaned.filter({ $0 == "\"" }).count % 2 == 1 { return nil }
        let typed = line.firstMatch(of: /[A-Za-z_]\w*$/).map { String($0.0) } ?? ""
        let head = String(line.dropLast(typed.count))
        let member = head.firstMatch(of: /\.\s*$/) != nil && head.firstMatch(of: /(?:^|[^\w$])\d+\.$/) == nil
        if typed.isEmpty && !member { return nil }
        if typed.first?.isNumber == true { return nil }
        let from = caret - typed.utf16.count
        let expected = member ? expectedTypes(head, symbols) : []
        let kinds = ["init", "struct", "enum", "class", "protocol", "case", "static", "property", "method", "keyword", "word"]

        var counts: [String: Int] = [:], order: [String] = []
        for t in texts {
            for w in strip(t).matches(of: /\b[A-Za-z_]\w+\b/.wordBoundaryKind(.simple)) where !keywords.contains(String(w.0)) {
                let word = String(w.0)
                if counts[word] == nil { order.append(word) }
                counts[word, default: 0] += 1
            }
        }
        let own = order.map { Symbol(name: $0, kind: "word", insert: $0, shown: $0, detail: "") }
        let candidates = member ? symbols.members + own
            : symbols.globals + keywords.map { Symbol(name: $0, kind: "keyword", insert: $0, shown: $0, detail: "") } + own

        let ranked = candidates
            .filter { !($0.kind == "word" && $0.name == typed && (counts[$0.name] ?? 0) < 2) }
            .map { ($0, score($0.name, typed)) }
            .filter { $0.1 >= 0 }
            .enumerated()
            .sorted { x, y in
                let ((a, ra), (b, rb)) = (x.element, y.element)
                let (ea, eb) = (expected.contains(a.detail), expected.contains(b.detail))
                if ea != eb { return ea }
                if ra != rb { return ra < rb }
                let (ka, kb) = (kinds.firstIndex(of: a.kind) ?? -1, kinds.firstIndex(of: b.kind) ?? -1)
                if ka != kb { return ka < kb }
                if a.name.utf16.count != b.name.utf16.count { return a.name.utf16.count < b.name.utf16.count }
                let c = a.shown.localizedCompare(b.shown)
                return c != .orderedSame ? c == .orderedAscending : x.offset < y.offset  // stable, as the page's sort
            }
        var seen = Set<String>()
        let entries = Array(ranked.map(\.element.0).filter { seen.insert($0.insert).inserted }.prefix(60))
        if entries.isEmpty || (entries.count == 1 && entries[0].insert == typed) { return nil }
        return Answer(from: from, entries: entries)
    }

    // 0 for a prefix, 1 for one in another case, 3 for the letters in order, -1 for no match
    static func score(_ name: String, _ typed: String) -> Int {
        if typed.isEmpty { return 1 }
        if name.hasPrefix(typed) { return 0 }
        if name.lowercased().hasPrefix(typed.lowercased()) { return 1 }
        guard let first = name.first, first.lowercased() == typed.first!.lowercased() else { return -1 }
        let letters = Array(typed.lowercased())
        var i = 0
        for c in name.lowercased() where i < letters.count && c == letters[i] { i += 1 }
        return i == letters.count ? 3 : -1
    }

    // after `around: .` or `mirrored(.`, the types that fit there, from the library's signatures
    static func expectedTypes(_ head: String, _ symbols: Symbols) -> Set<String> {
        var types = Set<String>()
        let label = head.firstMatch(of: /(\w+):\s*\.\s*$/).map { String($0.1) }
        let call = head.firstMatch(of: /(\w+)\(\s*\.\s*$/).map { String($0.1) }
        let named = label.flatMap { try? Regex<(Substring, Substring)>("[(,] ?\($0): \\[?(\\w+)") }
        for c in symbols.globals + symbols.members {
            if let named { for m in c.shown.matches(of: named) { types.insert(String(m.1)) } }
            if let call, c.shown.hasPrefix(call + "("), let t = c.shown.dropFirst(call.count + 1).firstMatch(of: /^\[?(\w+)[\],)?]/) { types.insert(String(t.1)) }
        }
        return types
    }

    // MARK: - reading signatures

    struct Param { let label, name, type: String; let optional, closure: Bool }

    // `name(label: ${placeholder}, …)`, a closure last becomes a trailing block
    static func call(_ name: String, _ ps: [Param]) -> (insert: String, shown: String) {
        let block = ps.last.map { $0.closure ? " {\n\t${\($0.name == "_" ? "content" : $0.name)}\n}" : "" } ?? ""
        let args = (block.isEmpty ? ps : Array(ps.dropLast())).map { "\($0.label == "_" ? "" : $0.label + ": ")${\($0.name == "_" ? "value" : $0.name)}" }
        let shown = ps.map { "\($0.label == "_" ? "" : $0.label + ": ")\($0.type)" }
        return (!block.isEmpty && args.isEmpty ? name + block : "\(name)(\(args.joined(separator: ", ")))\(block)", "\(name)(\(shown.joined(separator: ", ")))")
    }

    static func params(_ list: String) -> [Param] {
        splitTop(list).compactMap { item in
            let p = item.replacing(/@\w+(\([^)]*\))?\s*/, with: "")
            guard let colon = p.firstIndex(of: ":") else { return nil }
            let names = p[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace).map(String.init)
            let rest = p[p.index(after: colon)...]
            let equal = rest.firstMatch(of: /=(?!=)/)?.range.lowerBound
            let type = String(equal.map { rest[..<$0] } ?? rest).trimmingCharacters(in: .whitespacesAndNewlines)
            return Param(label: names.first ?? "", name: names.last ?? "", type: type, optional: equal != nil,
                         closure: type.contains("->") && !type.hasPrefix("["))
        }
    }

    // splits at the commas that aren't inside brackets
    static func splitTop(_ text: String) -> [String] {
        var parts: [String] = []
        var depth = 0
        var current = ""
        var chars = Array(text)[...]
        while let c = chars.popFirst() {
            if c == "-", chars.first == ">" { current += "->"; chars.removeFirst(); continue }
            if "([<{".contains(c) { depth += 1 } else if ")]>}".contains(c) { depth -= 1 } else if c == ",", depth == 0 {
                parts.append(current)
                current = ""
                continue
            }
            current.append(c)
        }
        parts.append(current)
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    // what is inside the parentheses that open at `open`
    static func between(_ text: String, _ open: String.Index) -> String {
        var depth = 0
        var i = open
        while i < text.endIndex {
            if text[i] == "(" { depth += 1 } else if text[i] == ")" {
                depth -= 1
                if depth == 0 { return String(text[text.index(after: open)..<i]) }
            }
            i = text.index(after: i)
        }
        return String(text[text.index(after: open)...])
    }

    // comments and strings blanked out, so what is left is code
    static func strip(_ text: String) -> String {
        let blank = { (s: Substring) in String(s.map { $0 == "\n" ? "\n" : " " }) }
        let noBlocks = text.replacing(/\/\*[\s\S]*?\*\//) { blank($0.0) }
        return noBlocks.replacing(/"(?:\\.|[^"\\\n])*"|\/\/[^\n]*/) { m in
            m.0.first == "\"" ? "\"" + String(repeating: " ", count: m.0.count - 2) + "\"" : blank(m.0)
        }
    }
}

nonisolated(unsafe) private let scan = /[{}]|\b(public\s+)?(?:(?:final|indirect)\s+)?(struct|enum|protocol|extension|class)\s+([A-Za-z_][\w.]*)|\bpublic\s+(static\s+)?func\s+([A-Za-z_]\w*)\s*(?:<[^>]*>)?\s*\(|\bpublic\s+init\s*\(|\bpublic\s+(static\s+)?(?:var|let)\s+([A-Za-z_][\w\s,]*?)\s*[:=]|^[ \t]*case\s+([^\n=:{}]+)/.anchorsMatchLineEndings().wordBoundaryKind(.simple)
