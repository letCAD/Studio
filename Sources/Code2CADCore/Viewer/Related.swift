import Foundation

// Which sizes a layer's code reads: its function or struct, and the project's functions that one calls, a few levels down.
// While a layer is isolated the viewers list only those sizes.
public struct RelatedSizes: Sendable {
    private let qualified: Set<String>  // fields read as `.field`
    private let bare: Set<String>  // "Owner.field", read inside Owner without a dot

    public func reads(owner: String, field: String) -> Bool {
        qualified.contains(field) || bare.contains("\(owner).\(field)")
    }

    // texts: the model's Swift files by name. Nil when `find` isn't in `file`
    public init?(texts: [String: String], file: String, find: String, levels: Int = 4) {
        guard let text = texts[file], let start = text.range(of: find)?.lowerBound else { return nil }
        let files = texts.keys.sorted()  // as the page had them, by name

        var defs: [String: [(file: String, at: String.Index, owner: String?)]] = [:]
        for f in files {
            let t = texts[f]!
            for m in t.matches(of: defLine) {
                let name = String(m.1 ?? m.2 ?? "")
                defs[name, default: []].append((f, m.range.lowerBound, ownerAt(t, m.range.lowerBound)))
            }
        }

        var qualified = Set<String>(), bare = Set<String>(), visited = Set<String>()
        func visit(_ f: String, _ at: String.Index, _ owner: String?, _ depth: Int) {
            let t = texts[f]!
            let key = "\(f):\(t.utf16Offset(of: at))"
            guard visited.insert(key).inserted else { return }
            let body = block(t, at).replacing(lineComment, with: "").replacing(stringLiteral, with: "\"\"")
            for m in body.matches(of: word) {
                if m.1 != nil { qualified.insert(String(m.2)) } else { bare.insert("\(owner ?? "undefined").\(m.2)") }
            }
            guard depth < levels else { return }
            for m in body.matches(of: callWord) {
                guard let found = defs[String(m.2)] else { continue }
                let receiver = m.1.map { $0.lowercased() }
                // several functions share a name, such as build: the one on the type the receiver is named after
                let picked = found.count == 1 ? found
                    : receiver != nil && receiver != "self" ? found.filter { $0.owner?.lowercased().contains(receiver!) == true }
                    : found.filter { $0.owner == owner }
                for d in picked { visit(d.file, d.at, d.owner, depth + 1) }
            }
        }
        let own = find.firstMatch(of: typeStart).map { String($0.1) }
        visit(file, start, own ?? ownerAt(text, start), 0)
        self.qualified = qualified
        self.bare = bare
    }

    // the sizes a layer reads, by key, for each layer whose code was found
    public static func byLayer(texts: [String: String], layers: [(label: String, file: String?, find: String?)],
                               sizes: [(key: String, owner: String, field: String)], levels: Int = 1) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for layer in layers {
            guard let file = layer.file, let find = layer.find, let related = RelatedSizes(texts: texts, file: file, find: find, levels: levels) else { continue }
            out[layer.label] = sizes.filter { related.reads(owner: $0.owner, field: $0.field) }.map(\.key)
        }
        return out
    }
}

nonisolated(unsafe) private let ownerLine = /^(?:public\s+)?(?:final\s+)?(?:struct|extension|class|enum)\s+(\w+)/.anchorsMatchLineEndings()
nonisolated(unsafe) private let typeStart = /^(?:struct|extension|class|enum)\s+(\w+)/
nonisolated(unsafe) private let defLine = /\bfunc\s+(\w+)|\bvar\s+(\w+)\s*:[^=\n{]*\{/.wordBoundaryKind(.simple)
nonisolated(unsafe) private let lineComment = /\/\/.*$/.anchorsMatchLineEndings()
nonisolated(unsafe) private let stringLiteral = /"(?:\\.|[^"\\])*"/
nonisolated(unsafe) private let word = /(\.)?\b([A-Za-z_]\w*)\b/.wordBoundaryKind(.simple)
nonisolated(unsafe) private let callWord = /(?:(\w+)\s*\.\s*)?\b(\w+)\b/.wordBoundaryKind(.simple)

// the struct, extension, class or enum declared last before `at`
private func ownerAt(_ text: String, _ at: String.Index) -> String? {
    text.matches(of: ownerLine).last { $0.range.lowerBound <= at }.map { String($0.1) }
}

// the braces after `at`: a function's body, or a struct's
private func block(_ text: String, _ at: String.Index) -> String {
    guard let open = text[at...].firstIndex(of: "{") else { return "" }
    var depth = 0
    var i = open
    while i < text.endIndex {
        let c = text[i]
        if c == "{" { depth += 1 } else if c == "}" {
            depth -= 1
            if depth == 0 { return String(text[open...i]) }
        }
        i = text.index(after: i)
    }
    return String(text[open...])
}
