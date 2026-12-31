import Foundation

// A `var` that holds one of the project's own enums is a choice by name, without a comment:
//     enum Tabs { case two, fcs = "FCS II", futures }
//     var tabs = Tabs.futures     or     var tabs: Tabs = .futures
// Outside the model's code its value is the place of the case in the enum, so every size stays a number to the viewers.
// An enum whose cases carry values can't be chosen this way, nor can one from a library, whose cases aren't in the text
struct EnumSize: Equatable {
    let owner: [String]  // the types it is in, from the outside
    let field, type: String  // the enum as the code calls it there, `Tabs` or `Fin.Tabs`
    let names, titles: [String]  // its cases, and how they're shown: the text a case has, else its name in words
    let name: String  // the case that is written
    let line, column: Int  // of that name, from 0, in UTF-16
    let written: Range<Int>  // `Tabs.futures` or `.futures`, in the file's UTF-8

    var value: Int { names.firstIndex(of: name)! }

    // each file's, in the order they are written
    static func find(in texts: [String: String]) -> [String: [EnumSize]] {
        let texts = texts.filter { $0.key.hasSuffix(".swift") }
        guard texts.values.contains(where: { $0.contains("enum ") }) else { return [:] }
        let files = texts.sorted { $0.key < $1.key }.map { (name: $0.key, code: TypeCode.read($0.value)) }
        var enums: [[String]: [(file: String, cases: [Case])]] = [:]
        for (file, types) in files {
            for type in types where type.kind == "enum" {
                if let path = type.path, let cases = type.cases { enums[path, default: []].append((file, cases)) }
            }
        }
        var out: [String: [EnumSize]] = [:]
        for (file, types) in files {
            let sizes = types.filter { ["struct", "class", "actor"].contains($0.kind) }.flatMap { type in
                type.variables.compactMap { size($0, in: type, file, enums) }
            }
            if !sizes.isEmpty { out[file] = sizes.sorted { $0.written.lowerBound < $1.written.lowerBound } }
        }
        return out
    }

    struct Case: Equatable { let name, title: String }

    private static func size(_ v: TypeCode.Variable, in type: TypeCode, _ file: String, _ enums: [[String]: [(file: String, cases: [Case])]]) -> EnumSize? {
        guard let owner = type.path else { return nil }
        // the nearest one with that name, from the type outwards, as Swift looks it up
        let called = v.type.split(separator: ".").map(String.init)
        guard let found = (0...owner.count).reversed().lazy.compactMap({ enums[owner.prefix($0) + called] }).first,
              let cases = found.first(where: { $0.file == file })?.cases ?? (found.count == 1 ? found[0].cases : nil),
              cases.count > 1, cases.contains(where: { $0.name == v.name }) else { return nil }
        return EnumSize(owner: owner, field: v.field, type: v.type, names: cases.map(\.name), titles: cases.map(\.title), name: v.name,
                        line: v.line, column: v.column, written: v.written)
    }
}

// a type in a file, with what is directly in its braces
private struct TypeCode {
    struct Variable {
        let field, type, name: String
        let line, column: Int
        let written: Range<Int>
    }
    let path: [String]?  // nil inside a function, where nothing else can name it
    let kind: String
    let cases: [EnumSize.Case]?
    let variables: [Variable]

    static func read(_ text: String) -> [TypeCode] {
        let clean = EdgeEdit.masked(text), t = Units(clean)
        struct Open { let path: [String]?, kind: String?, at: Int; var inside: [Range<Int>] = [] }
        var open: [Open] = [], out: [TypeCode] = [], from = 0
        for i in 0..<t.count {
            if t.is(i, "{") {
                let found = clean.slice(utf16: from, i).matches(of: /\b(struct|class|actor|extension|enum)\s+([\w.]+)/).last { !["func", "var", "let", "subscript"].contains($0.2) }
                let around = open.isEmpty ? [] : open.last!.kind == nil ? nil : open.last!.path
                open.append(Open(path: found.flatMap { f in around.map { $0 + f.2.split(separator: ".").map(String.init) } }, kind: found.map { String($0.1) }, at: i))
                from = i + 1
            } else if t.is(i, "}") {
                from = i + 1
                guard let type = open.popLast() else { continue }
                if !open.isEmpty { open[open.count - 1].inside.append(type.at..<i + 1) }
                guard let kind = type.kind else { continue }
                // the same length, without what nested braces hold
                var units = Array(t.u[(type.at + 1)..<i])
                for range in type.inside { for k in range where !t.is(k, "\n") { units[k - type.at - 1] = 32 } }
                let direct = String(decoding: units, as: UTF16.self)
                out.append(TypeCode(path: type.path, kind: kind, cases: kind == "enum" ? cases(direct, at: type.at + 1, text) : nil,
                                    variables: kind == "enum" ? [] : variables(direct, at: type.at + 1, text)))
            }
        }
        return out
    }

    // nil when they aren't all plain names, or when some are only there on some systems
    private static func cases(_ direct: String, at start: Int, _ text: String) -> [EnumSize.Case]? {
        guard !direct.contains("#"), !direct.contains("@") else { return nil }
        var out: [EnumSize.Case] = []
        for word in direct.matches(of: /\bcase\s/) {
            var rest = direct[word.range.upperBound...], more = true
            while more {
                guard let one = rest.prefixMatch(of: /\s*`?(\w+)`?[ \t]*(\()?(?:=([^,;\n]*))?\s*(,)?/), one.2 == nil, !["init", "self", "Type"].contains(one.1) else { return nil }
                var title = words(String(one.1))
                if let raw = one.3 {
                    let from = start + direct.utf16.distance(from: direct.startIndex, to: raw.startIndex)
                    let written = text.slice(utf16: from, from + raw.utf16.count)
                    if let said = written.firstMatch(of: /^\s*"([^"\\]*[^"\\\s][^"\\]*)"/) { title = String(said.1) }
                }
                out.append(.init(name: String(one.1), title: title))
                more = one.4 != nil
                rest = rest[one.range.upperBound...]
            }
        }
        return out
    }

    // `var tabs = Tabs.futures` and `var tabs: Tabs = .futures`. A private one is the code's own business
    private static func variables(_ direct: String, at start: Int, _ text: String) -> [Variable] {
        direct.matches(of: /(?m)^[ \t]*(?:(?:public|internal|package)[ \t]+)?var[ \t]+(\w+)[ \t]*(?::[ \t]*([\w.]+)[ \t]*)?=[ \t]*(([\w.]*)\.(\w+))[ \t\r]*$/).compactMap { found in
            let type = found.2.map(String.init) ?? String(found.4)
            guard !type.isEmpty else { return nil }
            func place(_ index: String.Index) -> Int { start + direct.utf16.distance(from: direct.startIndex, to: index) }
            let before = text.slice(utf16: 0, place(found.5.startIndex))
            let first = text.slice(utf16: 0, place(found.3.startIndex)).utf8.count
            return Variable(field: String(found.1), type: type, name: String(found.5),
                            line: before.utf16.count { $0 == 10 }, column: before.utf16.reversed().prefix { $0 != 10 }.count,
                            written: first..<first + found.3.utf8.count)
        }
    }
}
