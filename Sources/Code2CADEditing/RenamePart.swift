import Code2CADCore
import Foundation

// Gives a part another name in all the places that go by it: the struct that makes it with its uses and its file, or the
// text in `.part("lid")`, and then code2cad.json, simulation.json and the marks in comments, which name parts. Nothing is
// written here, the answer is the edits
public func renamePart(_ asked: RenameRequest) -> RenameAnswer {
    do { return try Renaming(asked).answer() } catch let refusal as Refusal { return RenameAnswer(problem: refusal.text) } catch { return RenameAnswer(problem: "\(error)") }
}

private struct Refusal: Error { let text: String }

// names in the program that runs a model, and the one Studio looks for
private let studioNames: Set<String> = ["Model", "Main", "Design", "Parameter", "Assembly", "Layer", "View", "Report", "PartPaint", "PartMaterial", "Code2CAD", "Code2CADModel", "Code2CADSizes"]
private let swiftWords: Set<String> = ["Self", "Any", "Type", "Protocol"]

private struct Renaming {
    private enum Source {
        case type(String)
        case text(SwiftNames.Text)
    }
    let asked: RenameRequest
    let names: SwiftNames
    let texts: [SwiftNames.Text]
    var given: Set<String> { Set(texts.filter(\.names).map(\.value)) }  // by `.part("…")` and `.ghost("…")`

    init(_ asked: RenameRequest) {
        self.asked = asked
        names = SwiftNames(asked.code.map { ($0.path, $0.text) }, module: asked.module)
        texts = names.texts()
    }

    func answer() throws -> RenameAnswer {
        if let broken = names.files.first(where: { $0.tree.hasError }) { throw Refusal(text: "\(file(broken.path)) has a mistake in it, fix that first") }
        guard let part = asked.parts.first(where: { $0.name == asked.part }) else { throw Refusal(text: "Wait until the model is built, then try again") }
        let source = try source(of: part)
        guard let typed = asked.to else { return RenameAnswer(name: shown(source)) }
        switch source {
        case .type(let old):
            let new = try Self.typeName(typed)
            return try RenameAnswer(name: new, rename: new == old ? nil : rename(type: old, to: new))
        case .text(let text):
            let new = try Self.textName(typed, like: text.value)
            return try RenameAnswer(name: new, rename: new == text.value ? nil : rename(text, to: new))
        }
    }

    // MARK: - what names it now

    private func source(of part: RenameRequest.Part) throws -> Source {
        let named = texts.filter { $0.names && $0.value == part.name }
        if !named.isEmpty {
            guard named.count == 1, texts.filter({ $0.value == part.name }).count == 1 else { throw Refusal(text: "“\(part.name)” is written in several places in the code, rename it there") }
            return .text(named[0])
        }
        guard let type = part.owner, !type.isEmpty, isNumbered(part.name, partName(ofType: type)) else {
            throw Refusal(text: "Its name isn't a struct's or in a .part(\"…\"), rename it in the code")
        }
        let declared = names.declarations(of: type).filter(\.isType)
        guard !declared.isEmpty else { throw Refusal(text: "\(type) isn't this model's own. Give the part a name after it in the code, like .part(\"\(part.name)\")") }
        let outside = declared.filter { $0.scope == .everywhere }
        guard outside.count == 1 else {
            throw Refusal(text: outside.isEmpty ? "\(type) is inside another type, rename it in the code" : "\(type) is written more than once, rename it in the code")
        }
        return .type(type)
    }

    // the list's words where they lead back to the same struct, "Battery cup"; else its own name, as for USBCover
    private func shown(_ source: Source) -> String {
        switch source {
        case .text(let text): return text.value
        case .type(let type):
            let label = partLabel(partName(ofType: type))
            return (try? Self.typeName(label)) == type ? label : type
        }
    }

    // MARK: - the new name

    private static func pieces(_ typed: String) throws -> [String] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { throw Refusal(text: "Type a name") }
        guard text.allSatisfy({ $0.isLetter || $0.isNumber && $0.isASCII || " -_".contains($0) }) else { throw Refusal(text: "Use only letters, digits and spaces") }
        guard first.isLetter else { throw Refusal(text: "Start with a letter") }
        return text.split { " -".contains($0) }.map(String.init)
    }

    // BatteryCup for "Battery cup"
    static func typeName(_ typed: String) throws -> String {
        let name = try pieces(typed).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        guard !swiftWords.contains(name) else { throw Refusal(text: "\(name) is a word of Swift's own") }
        return name
    }

    // "rail-bolts", "rail_bolts" or "rail bolts", as the old one was written
    private static func textName(_ typed: String, like old: String) throws -> String {
        let between = old.contains("_") ? "_" : old.contains(" ") ? " " : "-"
        let name = try pieces(typed).joined(separator: between)
        return old == old.lowercased() ? name.lowercased() : name
    }

    // "cup", or "cup-2" for the second one
    private func isNumbered(_ name: String, _ base: String) -> Bool {
        name == base || name.hasPrefix(base + "-") && !name.dropFirst(base.count + 1).isEmpty && name.dropFirst(base.count + 1).allSatisfy(\.isNumber)
    }

    private func checkFree(_ base: String, besides mine: (String) -> Bool) throws {
        let others = Set(asked.parts.map(\.name)).union(given).filter { !mine($0) }
        guard !others.contains(where: { isNumbered($0, base) }) else { throw Refusal(text: "There is already a part called \(partLabel(base))") }
    }

    // MARK: - by its struct

    private func rename(type old: String, to new: String) throws -> PartRename {
        let (base, after) = (partName(ofType: old), partName(ofType: new))
        let mine = { (name: String) in !given.contains(name) && isNumbered(name, base) }
        if asked.taken.contains(new) { throw Refusal(text: "\(new) is one of letCAD's own names") }
        if studioNames.contains(new) { throw Refusal(text: "Studio needs the name \(new) itself") }
        if SwiftColors.systemGlobals.contains(new) { throw Refusal(text: "\(new) is one of Swift's own names") }
        try checkFree(after, besides: mine)
        if names.uses(new) { throw Refusal(text: "The code already uses the name \(new)") }

        var changes: [String: [FileEdit.Change]] = [:]
        for (file, token) in names.references(toGlobalType: old) {
            let ticked = token.text.hasPrefix("`")
            changes[names.files[file].path, default: []].append(.init(at: token.positionAfterSkippingLeadingTrivia.utf8Offset + (ticked ? 1 : 0), old: old, new: new))
        }
        var moves: [String: String] = [:]
        if let home = names.declarations(of: old).first(where: { $0.isType && $0.scope == .everywhere }).map({ names.files[$0.file].path }), file(home) == "\(old).swift" {
            let to = (home as NSString).deletingLastPathComponent + "/\(new).swift"
            if asked.code.contains(where: { $0.path != home && $0.path.lowercased() == to.lowercased() }) { throw Refusal(text: "There is already a \(new).swift") }
            moves[home] = to
        }
        var done = try finish(changes, moves, type: (old, new)) { mine($0) ? after + $0.dropFirst(base.count) : nil }
        done.type = [old, new]
        return done
    }

    // MARK: - by a text

    private func rename(_ text: SwiftNames.Text, to new: String) throws -> PartRename {
        try checkFree(new) { $0 == text.value }
        let change = FileEdit.Change(at: text.at, old: text.value, new: new)
        return try finish([names.files[text.file].path: [change]], [:], type: nil) { $0 == text.value ? new : nil }
    }

    // MARK: - everything that goes by the part's name

    private func finish(_ code: [String: [FileEdit.Change]], _ moves: [String: String], type: (old: String, new: String)?, _ renamed: (String) -> String?) throws -> PartRename {
        var changes = code, patterns: [(text: String, file: String)] = []
        for i in names.files.indices {
            let path = names.files[i].path
            let found = marks(i, type, renamed)
            changes[path, default: []] += found.changes
            patterns += found.patterns.map { ($0, file(path)) }
        }
        if let config = asked.config {
            let found = self.config(config, moves, type, renamed)
            changes[config.path] = found.changes
            patterns += found.patterns.map { ($0, file(config.path)) }
        }
        if let tests = asked.tests { changes[tests.path] = try self.tests(tests, renamed) }

        let all = asked.code + [asked.config, asked.tests].compactMap { $0 }
        let edits = all.filter { changes[$0.path]?.isEmpty == false || moves[$0.path] != nil }.map { FileEdit(file: $0.path, to: moves[$0.path], text: $0.text, changes: changes[$0.path] ?? []) }
        try checkModel(edits, type)

        let parts = Dictionary(asked.parts.compactMap { part in renamed(part.name).map { (part.name, $0) } }, uniquingKeysWith: { a, _ in a })
        var done = PartRename(edits: edits, parts: parts)
        done.files = Dictionary(uniqueKeysWithValues: moves.map { (file($0.key), file($0.value)) })
        for (pattern, file) in patterns where parts.contains(where: { matches(pattern, $0.key) && !matches(pattern, $0.value) }) {
            let note = "“\(pattern)” in \(file) no longer matches it"
            if !done.notes.contains(note) { done.notes.append(note) }
        }
        return done
    }

    // the model that is opened must be the same one after it
    private func checkModel(_ edits: [FileEdit], _ type: (old: String, new: String)?) throws {
        guard let type else { return }
        func root(_ edited: Bool) throws -> ModelRoot? {
            func text(_ file: RenameRequest.File) -> String { edited ? edits.first { $0.file == file.path }?.applied(to: file.text) ?? file.text : file.text }
            let named = asked.config.flatMap { try? JSONDecoder().decode(Config.self, from: Data(text($0).utf8)) }?.model
            let code = asked.code.filter { file($0.path) != "main.swift" }.map { file in (edits.first { $0.file == file.path }?.to.flatMap { edited ? $0 : nil } ?? file.path, text(file)) }
            return try ModelRoot.find(in: Dictionary(code, uniquingKeysWith: { a, _ in a }), named: named)
        }
        guard let before = (try? root(false)) ?? nil else { return }
        let wanted: ModelRoot = switch before {
        case .model(let name): .model(name == type.old ? type.new : name)
        case .solid(let name): .solid(name == type.old ? type.new : name)
        }
        guard (try? root(true)) == wanted else { throw Refusal(text: "Studio finds the model by the name \(type.old), so it has to stay") }
    }

    // `// requirement: wall(cup, cap)`, `gap(battery / cup)` and `// color: cup, lid_*`, only where Studio reads them as
    // such, and the struct's name where it is a group: `// 1...5 Cup: Wall`
    private func marks(_ i: Int, _ type: (old: String, new: String)?, _ renamed: (String) -> String?) -> (changes: [FileEdit.Change], patterns: [String]) {
        let file = names.files[i], scan = scanSizes([file.path: file.text])
        let lists = Set(scan.requirements.map(\.parts) + scan.colors.map(\.parts)).subtracting([[]])
        var changes: [FileEdit.Change] = [], patterns: [String] = []
        for (at, comment) in names.comments(i) {
            func change(_ word: Substring, _ new: String) { changes.append(.init(at: at + comment.utf8.distance(from: comment.startIndex, to: word.startIndex), old: String(word), new: new)) }
            func trimmed(_ text: Substring) -> Substring {
                let start = text.drop { $0.isWhitespace }
                return start.last.map { _ in start[...start.lastIndex { !$0.isWhitespace }!] } ?? start
            }
            var items: [Substring] = []
            if let found = comment.firstMatch(of: /^\/\/\s*(?:code2cad:\s*)?requirement:?\s+(?:wall|gap)\s*\(([^)]*)\)/) { items = found.1.split(separator: ",").map(trimmed).filter { !$0.isEmpty } }
            else if let found = comment.firstMatch(of: /^\/\/\s*(?:code2cad:\s*)?colou?r:?\s+(\S.*)$/) { items = found.1.split { $0 == "," || $0 == " " } }
            if lists.contains(items.map(String.init)) {
                for name in items.flatMap({ $0.split(separator: "/").map(trimmed) }) {
                    if name.contains("*") { patterns.append(String(name)) } else if let new = renamed(String(name)) { change(name, new) }
                }
            }
            if let type, let group = comment.firstMatch(of: /^\/\/\s*(?:code2cad:|size|toggle|advanced|requirement|-?[0-9.]+\s*(?:\.\.\.|,)).*?[\s)](\w+):\s/), group.1 == type.old,
               (scan.marks.map { ($0.group, $0.line) } + scan.requirements.map { ($0.group, $0.line) }).contains(where: { $0.0 == type.old && (0...2).contains($0.1 - line(at, in: file.text)) }) {
                change(group.1, type.new)
            }
        }
        return (changes, patterns)
    }

    private func line(_ at: Int, in text: String) -> Int { text.utf8.prefix(at).count { $0 == 10 } }

    private func config(_ file: RenameRequest.File, _ moves: [String: String], _ type: (old: String, new: String)?, _ renamed: (String) -> String?) -> (changes: [FileEdit.Change], patterns: [String]) {
        let texts = JSONText.all(in: file.text)
        var changes: [FileEdit.Change] = [], patterns: [String] = []
        func change(_ text: JSONText, _ new: String) { if new != text.value { changes.append(.init(at: text.at, old: text.written, new: Self.quoted(new))) } }
        func name(_ text: JSONText, _ value: String) -> String {
            if value.contains("*") { patterns.append(value) }
            return renamed(value) ?? value
        }
        let layers = (try? JSONDecoder().decode(Config.self, from: Data(file.text.utf8)))?.layers ?? []
        for text in texts where !text.isKey {
            switch text.path {
            case ["parts", "#", "match"], ["layers", "#", "parts", "#"]: change(text, name(text, text.value))
            // a layer called after its only part
            case ["layers", "#", "label"]:
                if let only = layers.first(where: { $0.label == text.value })?.parts, only.count == 1, let new = renamed(only[0]), partLabel(only[0]).lowercased() == text.value.lowercased() { change(text, partLabel(new)) }
            case ["layers", "#", "code", "#"]:
                if let move = moves.first(where: { self.file($0.key) == text.value }) { change(text, self.file(move.value)); continue }
                guard let type, let word = try? Regex("\\b(struct|extension)(\\s+)\(NSRegularExpression.escapedPattern(for: type.old))\\b", as: (Substring, Substring, Substring).self) else { continue }
                change(text, text.value.replacing(word) { "\($0.output.1)\($0.output.2)\(type.new)" })
            case ["clearance", "touching", "#"], ["clearance", "pressed", "#"], ["clearance", "skip", "#"]:
                let sides = text.value.components(separatedBy: "/")
                change(text, sides.map { side in
                    let word = side.trimmingCharacters(in: .whitespaces), new = name(text, word)
                    return new == word ? side : side.replacingOccurrences(of: word, with: new)
                }.joined(separator: "/"))
            case ["model"], ["groups", "#"]: if let type, text.value == type.old { change(text, type.new) }
            default: break
            }
        }
        return (changes, patterns)
    }

    private func tests(_ file: RenameRequest.File, _ renamed: (String) -> String?) throws -> [FileEdit.Change] {
        let texts = JSONText.all(in: file.text)
        return try texts.compactMap { text in
            let isPart = text.isKey ? [["materials"], ["tests", "#", "supports"]].contains(text.path) : [["tests", "#", "part"], ["tests", "#", "clear"]].contains(text.path)
            guard isPart, let new = renamed(text.value) else { return nil }
            if text.isKey, new != text.value, texts.contains(where: { $0.isKey && $0.object == text.object && $0.value == new }) { throw Refusal(text: "simulation.json already has a \(new)") }
            return new == text.value ? nil : .init(at: text.at, old: text.written, new: Self.quoted(new))
        }
    }

    private static func quoted(_ text: String) -> String { text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }

    private func file(_ path: String) -> String { (path as NSString).lastPathComponent }
}
