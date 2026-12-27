import Foundation

// what a part is made of, from letCAD: a struct's `material` or a `.material(…)` call
public struct PartMaterial: Codable, Sendable, Equatable {
    public var name: String
    public var stiffness: Double  // MPa
    public var strength: Double?
    public var poisson: Double
    public var code: String  // as it is written, "petg" or "custom(stiffness: 2000)"
    public var owner: String?  // the struct whose `material` it is
    public var file: String?  // where the `.material(…)` is: its file's name, and the line and column of its "(", from 1
    public var line, column: Int?

    public init(name: String, stiffness: Double, strength: Double?, poisson: Double, code: String, owner: String? = nil, file: String? = nil, line: Int? = nil, column: Int? = nil) {
        (self.name, self.stiffness, self.strength, self.poisson, self.code) = (name, stiffness, strength, poisson, code)
        (self.owner, self.file, self.line, self.column) = (owner, file, line, column)
    }
}

// lines of a file replaced by others, only if they still say what they did
public struct CodeEdit: Codable, Sendable, Equatable {
    public var lines = true  // for the page's undo, beside its edits of numbers
    public var file: String
    public var at: Int  // from 0
    public var remove, insert: [String]
}

public enum MaterialCode {
    nonisolated(unsafe) private static let property = /^(\s*(?:(?:public|private|fileprivate|internal)\s+)?(?:var|let)\s+material\s*(?::\s*(?:LetCAD\.)?Material\s*)?=\s*)(.*?)(\s*(?:\/\/.*)?)$/
    nonisolated(unsafe) private static let color = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?(?:var|let)\s+color\b/

    // Writes a part's material where its code gives one already, or else in the struct that makes it, under its colour.
    // nil when neither is to be found
    public static func edit(_ files: [String: String], owner: String?, now: PartMaterial?, to code: String) -> CodeEdit? {
        let lines = files.mapValues { $0.components(separatedBy: "\n") }
        if let now, let file = now.file, let line = now.line, let column = now.column {
            guard let text = lines[file]?[safe: line - 1], let changed = call(text, at: column - 1, to: code) else { return nil }
            return CodeEdit(file: file, at: line - 1, remove: [text], insert: [changed])
        }
        guard let struct_ = now?.owner ?? owner, !struct_.isEmpty else { return nil }
        let start = try? Regex("^\\s*(?:(?:public|private|fileprivate|internal|final)\\s+)*struct\\s+\(NSRegularExpression.escapedPattern(for: struct_))\\b")
        guard let start else { return nil }
        for (file, text) in lines.sorted(by: { $0.key < $1.key }) {
            guard let top = text.firstIndex(where: { $0.firstMatch(of: start) != nil }), let open = text[top...].firstIndex(where: { $0.contains("{") }) else { continue }
            // OCCTSwift has a Material too
            let typed = (text.contains { $0.trimmingCharacters(in: .whitespaces).hasPrefix("import OCCTSwift") } ? "LetCAD.Material." : "Material.") + code
            var depth = 0, under: Int?
            for i in open..<text.count {
                let line = text[i]
                if depth == 1 {
                    if let found = line.wholeMatch(of: property) {
                        return CodeEdit(file: file, at: i, remove: [line], insert: [found.1 + typed + found.3])
                    }
                    if under == nil, line.contains(color) { under = i }
                }
                depth += braces(line)
                if depth <= 0 {
                    guard now == nil, i > open else { return nil }  // it's there, but written in a way that isn't read here, or `struct A {}`
                    let next = text[open + 1], inner = text[(open + 1)...i].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
                    let indent = i == open + 1 ? "    " : String(inner.prefix { $0 == " " || $0 == "\t" })
                    let line = "\(indent)let material = \(typed)"
                    if let under { return CodeEdit(file: file, at: under, remove: [text[under]], insert: [text[under], line]) }
                    // above the first line, with a blank one between when the struct begins with one
                    let blank = next.trimmingCharacters(in: .whitespaces).isEmpty
                    return CodeEdit(file: file, at: open, remove: [text[open]], insert: [text[open]] + (blank ? ["", line] : [line]))
                }
            }
        }
        return nil
    }

    // `.material(…)` with something else between its parentheses, which start at a byte of the line
    private static func call(_ line: String, at column: Int, to code: String) -> String? {
        let bytes = line.utf8
        guard column >= 0, column < bytes.count else { return nil }
        let start = bytes.index(bytes.startIndex, offsetBy: column)
        guard line[start...].hasPrefix("("), line[..<start].hasSuffix(".material") else { return nil }
        var depth = 0, quoted = false, escaped = false
        for i in line[start...].indices {
            let c = line[i]
            if escaped { escaped = false; continue }
            if quoted, c == "\\" { escaped = true; continue }
            if c == "\"" { quoted.toggle() }
            if quoted { continue }
            if c == "(" { depth += 1 }
            if c == ")" { depth -= 1; if depth == 0 { return line[...start] + "." + code + line[i...] } }
        }
        return nil
    }

    // how much deeper a line goes, apart from what is in texts and comments
    private static func braces(_ line: String) -> Int {
        var depth = 0, quoted = false, before: Character = " "
        for c in line {
            if c == "\"", before != "\\" { quoted.toggle() }
            if !quoted {
                if c == "/", before == "/" { break }
                if c == "{" { depth += 1 }
                if c == "}" { depth -= 1 }
            }
            before = c
        }
        return depth
    }
}

extension Array {
    fileprivate subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
