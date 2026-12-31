import Foundation

// A template is a named version of a solid, kept in its type as plain Swift:
//     extension Fin {
//         static var rake: Fin { Fin(height: 118, sweep: 38) }
//         static var bigRake: Fin { var fin = rake; fin.height = 140; return fin }
//     }
// Choosing one in the viewer moves the sliders to its values, which writes them into the code like any other change of a
// slider. Nothing is tied to it after that. What a template doesn't say stays as it is, as it does in Swift, where
// `Fin(sweep: 38)` has the height written in the struct. It is read from the text, so its values have to be plain ones
public struct Template: Codable, Sendable, Equatable {
    public let owner, name, label: String  // "Fin", "bigRake", "Big rake"
    public let file: String
    public let line: Int  // of its name, from 0
    public fileprivate(set) var values: [String: Double] = [:]  // by the key of the size, true is 1, an enum's case its place
    public fileprivate(set) var stays: [String] = []  // keys of what other templates of the type set and this one doesn't
    public fileprivate(set) var problem: String?  // why it can't be chosen
}

// what the Mac app's menu says of one type's templates; the browser page's model/templates.js says the same
public struct TemplateMenu: Sendable, Equatable {
    public let owner: String
    public let templates: [Template]
    public let at: Template?  // the one the sizes are at: the one chosen last, or else the one that says the most
    public let title: String
    public let notes: [String]

    // chosen: type: the name of the template chosen last. labels: what each size is called, by its key
    public static func all(_ templates: [Template], values: [String: Double], chosen: [String: String], labels: [String: String]) -> [TemplateMenu] {
        var owners: [String] = []
        for template in templates where !owners.contains(template.owner) { owners.append(template.owner) }
        return owners.map { owner in
            let own = templates.filter { $0.owner == owner }, fit = own.filter { $0.problem == nil }
            let matching = fit.filter { $0.values.allSatisfy { values[$0.key] == $0.value } }
            let most = matching.map(\.values.count).max()
            let last = fit.first { $0.name == chosen[owner] }
            let at = matching.first { $0 == last } ?? matching.first { $0.values.count == most }
            var notes = own.compactMap { one in one.problem.map { "\(one.label) can't be chosen. \($0)" } }
            if let at, !at.stays.isEmpty {
                notes.insert("\(at.label) doesn't set \(at.stays.map { labels[$0] ?? $0 }.joined(separator: ", ")), which stays as it was", at: 0)
            }
            return TemplateMenu(owner: owner, templates: own, at: at, title: at?.label ?? last.map { "\($0.label), changed" } ?? "Choose…", notes: notes)
        }
    }
}

public enum TemplateCode {
    // a size with a slider, as the report has it
    public struct Size: Sendable {
        let key, owner, field: String
        let min, max: Double
        let choices: [Double]?
        let isWhole: Bool
        let cases: [String]?  // the names of an enum's, whose places are the choices
        public init(key: String, owner: String, field: String, min: Double, max: Double, choices: [Double]? = nil, isWhole: Bool = false, cases: [String]? = nil) {
            (self.key, self.owner, self.field, self.min, self.max, self.choices, self.isWhole, self.cases) = (key, owner, field, min, max, choices, isWhole, cases)
        }
    }

    // in the order of the code. texts: the model's files by name
    public static func find(in texts: [String: String], sizes: [Size]) -> [Template] {
        let owners = Set(sizes.map(\.owner))
        let written = texts.keys.sorted().flatMap { declared(in: texts[$0]!, file: $0, owners: owners) }
        var found = written.map { one in
            var template = Template(owner: one.owner, name: one.name, label: words(one.name), file: one.file, line: one.line)
            do throws(Unreadable) {
                template.values = try checked(values(of: one, among: written), one.owner, sizes)
                if template.values.isEmpty { template.problem = "It sets no sizes: write the ones it should have" }
            } catch {
                template.problem = error.why
            }
            return template
        }
        for i in found.indices where found[i].problem == nil {
            let others = found.filter { $0.owner == found[i].owner }.flatMap(\.values.keys)
            found[i].stays = sizes.map(\.key).filter { others.contains($0) && found[i].values[$0] == nil }
        }
        return found
    }

    private struct Unreadable: Error { let why: String }

    private struct Written {
        let owner, name, file: String
        let line: Int
        let code: String  // what is in its braces, or after its `=`
    }

    // MARK: - where they are

    // the `static var` and `static let` of the type itself, directly in the type or an extension of it
    private static func declared(in text: String, file: String, owners: Set<String>) -> [Written] {
        let code = EdgeEdit.masked(text), units = Units(code)
        return code.matches(of: /\b(?:struct|extension)\s+(\w+)\b[^{}]*\{/).flatMap { type -> [Written] in
            let owner = String(type.1), open = code.utf16Offset(of: type.range.upperBound) - 1
            let close = EdgeRules.closing(units, open)
            guard owners.contains(owner), close > open else { return [] }
            let body = code.index(utf16: open + 1)..<code.index(utf16: close)
            return code[body].matches(of: /\bstatic\s+(?:var|let)\s+(\w+)\s*(?::\s*(\w+)\s*)?(=|\{)\s*/).compactMap { found in
                let from = code.utf16Offset(of: found.range.upperBound), sign = code.utf16Offset(of: found.3.startIndex)
                guard depth(units, open + 1, code.utf16Offset(of: found.range.lowerBound)) == 0 else { return nil }
                let end = found.3 == "{" ? EdgeRules.closing(units, sign) : statementEnd(units, from, close)
                guard end >= from else { return nil }
                let inside = code.slice(utf16: from, end)
                let isOwn = [owner, "Self"].contains(String(found.2 ?? inside.prefixMatch(of: call).flatMap { $0.1 ?? $0.2 } ?? ""))
                guard isOwn else { return nil }
                let line = code[..<found.1.startIndex].count { $0.isNewline }
                return Written(owner: owner, name: String(found.1), file: file, line: line, code: inside)
            }
        }
    }

    private static func depth(_ t: Units, _ from: Int, _ to: Int) -> Int {
        (from..<max(from, to)).reduce(0) { $0 + (t.is($1, "{") ? 1 : t.is($1, "}") ? -1 : 0) }
    }

    // the end of the line or a `;`, past the lines of a call
    private static func statementEnd(_ t: Units, _ from: Int, _ to: Int) -> Int {
        var i = from
        while i < to, !t.is(i, "\n"), !t.is(i, ";") {
            if t.is(i, "(") || t.is(i, "[") || t.is(i, "{") {
                let close = EdgeRules.closing(t, i)
                guard close > i else { return to }
                i = close
            }
            i += 1
        }
        return min(i, to)
    }

    // MARK: - what they set

    nonisolated(unsafe) private static let call = /(?:(\w+)|\.init|(\w+)\.init)\s*\(/
    private static let notValues = Unreadable(why: "Studio can only read a template that is values, such as `Fin(height: 118)`")

    // by the name of the size, its text in the code
    private static func values(of one: Written, among all: [Written], after seen: Set<String> = []) throws(Unreadable) -> [String: String] {
        guard !seen.contains(one.name) else { throw Unreadable(why: "It is made from itself") }
        var known: [String: [String: String]] = [:]  // the `var fin` in its code
        // what stands for a value of the type: a call, another template, or one of its own variables
        func made(_ text: String) throws(Unreadable) -> [String: String] {
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let mine = known[text] { return mine }
            if let found = text.prefixMatch(of: call) {
                let type = (found.1 ?? found.2).map(String.init), units = Units(text)
                let open = text.utf16Offset(of: found.range.upperBound) - 1
                guard type == nil || type == one.owner || type == "Self", EdgeRules.closing(units, open) == units.count - 1 else { throw notValues }
                return try arguments(text.slice(utf16: open + 1, units.count - 1))
            }
            guard let name = text.wholeMatch(of: /(?:(\w*)\.)?(\w+)/), ["", one.owner, "Self"].contains(name.1.map(String.init) ?? ""),
                  let other = all.first(where: { $0.owner == one.owner && $0.name == name.2 }) else { throw notValues }
            return try values(of: other, among: all, after: seen.union([one.name]))
        }
        let statements = split(one.code, at: ["\n", ";"])
        for (i, statement) in statements.enumerated() {
            if let found = statement.wholeMatch(of: /(?s)(?:var|let)\s+(\w+)\s*(?::\s*\w+\s*)?=\s*(.+)/) {
                known[String(found.1)] = try made(String(found.2))
            } else if let found = statement.wholeMatch(of: /(?s)(\w+)\.(\w+)\s*=\s*(.+)/), known[String(found.1)] != nil {
                known[String(found.1)]![String(found.2)] = String(found.3)
            } else if i == statements.count - 1 {
                return try made(statement.replacing(/^return\s+/, with: ""))
            } else {
                throw notValues
            }
        }
        throw notValues
    }

    private static func arguments(_ text: String) throws(Unreadable) -> [String: String] {
        var out: [String: String] = [:]
        for argument in split(text, at: [","]) {
            guard let found = argument.wholeMatch(of: /(?s)(\w+)\s*:\s*(.+)/) else { throw notValues }
            out[String(found.1)] = String(found.2)
        }
        return out
    }

    // the pieces between those, outside brackets, without the empty ones
    private static func split(_ text: String, at ends: Set<Character>) -> [String] {
        var pieces = [""], depth = 0
        for c in text {
            if "([{".contains(c) { depth += 1 }
            if ")]}".contains(c) { depth -= 1 }
            if depth == 0, ends.contains(c) || c.isNewline && ends.contains("\n") { pieces.append("") } else { pieces[pieces.count - 1].append(c) }
        }
        return pieces.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    // each value on its slider; one that can't be set would leave another shape than the template's, so then none are
    private static func checked(_ values: [String: String], _ owner: String, _ sizes: [Size]) throws(Unreadable) -> [String: Double] {
        var out: [String: Double] = [:]
        for (field, text) in values.sorted(by: { $0.key < $1.key }) {
            guard let size = sizes.first(where: { $0.owner == owner && $0.field == field }) else { throw Unreadable(why: "\(field) has no slider") }
            if let cases = size.cases {
                guard let name = text.wholeMatch(of: /[\w.]*\.(\w+)/)?.1, let place = cases.firstIndex(of: String(name)) else {
                    throw Unreadable(why: "\(field) is \(text), and it can be \(cases.map { ".\($0)" }.joined(separator: ", "))")
                }
                out[size.key] = Double(place)
                continue
            }
            let digits = text.replacing("_", with: "")
            guard text == "true" || text == "false" || digits.wholeMatch(of: /-?[0-9]+(\.[0-9]+)?/) != nil else { throw Unreadable(why: "\(field) is not a plain number") }
            let value = sizeNumber(digits)
            guard size.choices?.contains(value) ?? (size.min...size.max).contains(value), !size.isWhole || value == value.rounded() else {
                let allowed = size.choices.map { all in all.map { numberText($0) }.joined(separator: ", ") } ?? "\(numberText(size.min)) to \(numberText(size.max))"
                throw Unreadable(why: "\(field) is \(text), and its slider goes \(size.choices == nil ? "from " : "")\(allowed)")
            }
            out[size.key] = value
        }
        return out
    }
}
