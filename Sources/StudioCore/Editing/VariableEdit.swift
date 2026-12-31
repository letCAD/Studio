import Foundation

// A number written inside a struct gets a name: the 3 of `.fillet(3)` becomes `rounding`, with `let rounding = 3` among the struct's
// other sizes. Where the struct has the same number again, the page asks whether that is the same size
public enum VariableEdit {
    public struct Place: Codable, Sendable, Equatable {
        public var file: String  // from the package's folder
        public var line, column: Int  // of its first digit, from 0, in UTF-16 like the page counts
        public init(file: String, line: Int, column: Int) { (self.file, self.line, self.column) = (file, line, column) }
    }
    public struct Other: Codable, Sendable, Equatable {
        public var place: Place
        public var text: String  // its line of the code
    }
    public struct Look: Codable, Sendable, Equatable {
        public var owner, name: String  // the name suggested
        public var known: [String] = []  // sizes of the struct with that value already
        public var others: [Other] = []  // the same number elsewhere in the struct
    }

    // a number of the code where a property of the struct around it can stand
    private struct Found {
        let place: Place
        let owner: String
        let value: Double
        let text: String  // without its sign
        let from, to: Int  // UTF-16
        let call: String?, label: String?, position: Int  // the call it is given to, and as which of its values
        let alone: Bool  // it is all of that value
        let isWhole: Bool  // of a range, which wants an Int
        let isFactor: Bool  // of a product, such as the 2 of `2 * wall`
    }

    public static func look(_ place: Place, in files: [(path: String, text: String)]) throws -> Look {
        let numbers = files.flatMap(numbers), number = try find(place, numbers)
        return Look(owner: number.owner, name: free(suggestion(number), in: number.owner, files), known: known(number, files),
                    others: others(number, numbers).map { other in Other(place: other.place, text: line(other.place, files)) })
    }

    // also: those of the others that are the same size. slider: `var rounding = 3  // 0...10` instead of a `let`
    public static func edits(_ place: Place, name: String, slider: Bool, also: [Place], in files: [(path: String, text: String)]) throws -> (edits: [FileEdit], file: String, find: String) {
        let numbers = files.flatMap(numbers), number = try find(place, numbers), owner = number.owner, isKnown = known(number, files).contains(name)
        guard name.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil, name != "_" else { throw ConfigError("A name is letters and digits, and starts with a letter, such as wallWidth") }
        guard !SwiftColors.keywords.contains(name), !["body", "color", "material", "self"].contains(name) else { throw ConfigError("\(name) means something else already, choose another name") }
        guard isKnown || free(name, in: owner, files) == name else { throw ConfigError("\(owner) already uses the name \(name)") }
        let same = others(number, numbers).filter { also.contains($0.place) }
        guard same.count == Set(also.map { "\($0)" }).count else { throw ConfigError("The code changed in the meantime") }

        var changes: [String: [FileEdit.Change]] = [:]
        for found in [number] + same {
            let text = files.first { $0.path == found.place.file }!.text
            // `depth: 3` of a cut is a Depth, which only a number written there becomes by itself
            let isDepth = found.call == "cut" && found.label == "depth" && found.alone
            changes[found.place.file, default: []].append(.init(at: text.slice(utf16: 0, found.from).utf8.count, old: found.text, new: isDepth ? ".mm(\(name))" : name))
        }
        var find = line(place, files), shown = place.file
        if !isKnown {
            let range = EdgeEdit.range(number.value, 0, nil)
            guard number.value > 0 || !slider, let size = EdgeEdit.declare(name, number.text, slider ? range : nil, whole: number.isWhole, in: owner, files) else {
                throw ConfigError(slider && number.value == 0 ? "A size of 0 has no range for a slider" : "There is no clear place for a size in \(owner), name it in the code")
            }
            changes[size.file, default: []].append(size.change)
            (find, shown) = (size.change.new.trimmingCharacters(in: .whitespacesAndNewlines), size.file)
        } else if let change = changes[place.file]?.first {
            find = find.replacingOccurrences(of: change.old, with: change.new)
        }
        return (files.compactMap { file in changes[file.path].map { FileEdit(file: file.path, text: file.text, changes: $0) } }, shown, find)
    }

    // the numbers of the code that are a size, and what letCAD calls each: not a count, a factor or an angle
    static func sizes(in files: [(path: String, text: String)]) -> [(place: Place, owner: String, name: String, text: String)] {
        files.flatMap(numbers).filter { number in
            !number.isWhole && !number.isFactor && !["rotated", "drafted", "repeated", "color"].contains(number.call)
                && !["twist", "scale", "degrees", "over", "turns", "angle"].contains(number.label)
        }.map { ($0.place, $0.owner, suggestion($0), $0.text) }
    }

    private static func find(_ place: Place, _ numbers: [Found]) throws -> Found {
        guard let found = numbers.first(where: { $0.place == place }) else { throw ConfigError("That number can't take a name of its own there") }
        return found
    }

    private static func others(_ number: Found, _ numbers: [Found]) -> [Found] {
        numbers.filter { $0.owner == number.owner && $0.place != number.place && $0.value == number.value && $0.isWhole == number.isWhole && !$0.isFactor }
    }

    private static func known(_ number: Found, _ files: [(path: String, text: String)]) -> [String] {
        guard !number.isWhole else { return [] }
        let scan = scanSizes(Dictionary(files.map { ($0.path, $0.text) }, uniquingKeysWith: { a, _ in a })), clean = files.map { EdgeEdit.masked($0.text) }
        let names = scan.constants.filter { $0.group == number.owner && $0.value == number.value }.map { ($0.field, $0.file, $0.line) }
            + scan.marks.filter { $0.owner == number.owner && $0.value == number.value && !$0.toggle && !$0.isWhole }.map { ($0.field, $0.file, $0.line) }
        return names.filter { name, file, line in
            // once in the struct, so that no other of that name hides it, and not an Int
            let own = clean.flatMap { text in EdgeEdit.types(text).filter { $0.name == number.owner && $0.close > $0.open }.map { text.slice(utf16: $0.open, $0.close) } }
            let said = own.reduce(0) { count, code in count + code.matches(of: /\b(?:let|var|for)\s+(\w+)/).count { $0.1 == name } }
            let code = files.first { $0.path == file }?.text.components(separatedBy: "\n")[line] ?? ""
            return said == 1 && !code.contains(/:\s*Int\b/) && !code.contains(/\bstatic\b/)
        }.map(\.0)
    }

    private static func line(_ place: Place, _ files: [(path: String, text: String)]) -> String {
        files.first { $0.path == place.file }?.text.components(separatedBy: "\n")[place.line].trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    // The name, or with a number after it, that nothing in the struct goes by. The `depth` of `depth: 3` or of `.depth` is no
    // use of the name, unless it is a function's own
    private static func free(_ base: String, in owner: String, _ files: [(path: String, text: String)]) -> String {
        let own = files.flatMap { file in
            let clean = EdgeEdit.masked(file.text)
            return EdgeEdit.types(clean).filter { $0.name == owner && $0.close > $0.open }.map { clean.slice(utf16: $0.open, $0.close) }
        }
        var used = Set(own.flatMap { $0.matches(of: /(?:self\s*\.\s*|\.\.[.<]\s*|(?<other>\.\s*|[(,]\s*(?=\w+\s*:)))?\b(\w+)/).filter { $0.other == nil }.map { String($0.2) } })
        used.formUnion(own.flatMap { $0.matches(of: /\bfunc\s+\w+[^{]*/) }.flatMap { $0.0.matches(of: /\w+/).map { String($0.0) } })
        return (1...).lazy.map { $0 == 1 ? base : "\(base)\($0)" }.first { !used.contains($0) }!
    }

    // what letCAD calls it
    private static func suggestion(_ number: Found) -> String {
        if number.isWhole { return "count" }
        if let label = number.label {
            switch label {
            case "d": return "diameter"
            case "r": return "radius"
            case "h": return "height"
            case "x", "y", "z": return "\(label)Offset"
            case "edges", "at", "in", "on", "from", "to", "by", "over": return label == "over" ? "angle" : "size"
            default: return SwiftColors.keywords.contains(label) ? "size" : label
            }
        }
        let names: [String] = switch number.call {
        case "fillet": ["rounding"]
        case "chamfer": ["chamfer"]
        case "Box": ["width", "depth", "height"]
        case "Rectangle", "Arch": ["width", "height"]
        case "Slot": ["length", "width"]
        case "rotated", "drafted": ["angle"]
        case "repeated": ["count"]
        default: []
        }
        return names.indices.contains(number.position) ? names[number.position] : "size"
    }

    // MARK: - reading

    private static func numbers(_ file: (path: String, text: String)) -> [Found] {
        let clean = EdgeEdit.masked(file.text), t = Units(clean), types = EdgeEdit.types(clean).filter { $0.close > $0.open }
        var lineStart = 0, line = 0, seen = 0
        let bytes = Array(file.text.utf8)
        var utf8 = 0, utf16 = 0
        func blank(_ i: Int) -> Bool { t.is(i, " ") || t.is(i, "\t") || t.is(i, "\n") || t.is(i, "\r") }
        return NumberCode(file.text).numbers.compactMap { number in
            // numbers come in order, so each place is counted from the one before
            utf16 += String(decoding: bytes[utf8..<number.range.lowerBound], as: UTF8.self).utf16.count
            utf8 = number.range.lowerBound
            while seen < utf16 { if t.is(seen, "\n") { line += 1; lineStart = seen + 1 }; seen += 1 }
            guard number.live, number.isNumber, let value = Double(number.text) else { return nil }
            let written = String(decoding: bytes[number.range], as: UTF8.self), signed = written.hasPrefix("-")
            let from = utf16 + (signed ? 1 : 0), to = utf16 + written.utf16.count
            guard let owner = types.filter({ $0.open < from && $0.close > to }).max(by: { $0.open < $1.open }), isInside(t, clean, owner.open, from) else { return nil }
            var before = from - 1, after = to
            while blank(before) { before -= 1 }
            while blank(after) { after += 1 }
            let around = argument(t, clean, from)
            let start = around.map { clean.slice(utf16: $0.start, from).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            let label = start.wholeMatch(of: /(\w+)\s*:.*/.dotMatchesNewlines()).map { String($0.1) }
            return Found(place: Place(file: file.path, line: line, column: from - lineStart), owner: owner.name, value: abs(value), text: signed ? String(written.dropFirst()) : written, from: from, to: to,
                         call: around?.call, label: label, position: around?.position ?? 0, alone: start.hasSuffix(":") && (t.is(after, ",") || t.is(after, ")")),
                         isWhole: (t.is(before, ".") || t.is(before, "<")) && t.is(before - 1, ".") || t.is(after, ".") && t.is(after + 1, "."),
                         isFactor: [before, after].contains { t.is($0, "*") || t.is($0, "/") })
        }
    }

    // in the braces of a `var` or a `func` of the type, where its properties can be used: not in the value of another property
    private static func isInside(_ t: Units, _ clean: String, _ open: Int, _ at: Int) -> Bool {
        var i = open + 1, start = i
        while i < at {
            guard t.is(i, "{") || t.is(i, "(") || t.is(i, "[") else {
                if t.is(i, "}") { start = i + 1 }
                i += 1
                continue
            }
            let close = EdgeRules.closing(t, i)
            guard close >= 0 else { return false }
            if close < at { if t.is(i, "{") { start = close + 1 }; i = close + 1; continue }
            guard t.is(i, "{") else { return false }
            // what the braces belong to: from its own `var` or `func`, after the properties before it
            let head = clean.slice(utf16: start, i)
            guard let last = head.matches(of: /\b(var|func|let|init|subscript|struct|enum|class|actor)\b/).last, ["var", "func"].contains(last.1) else { return false }
            let line = head[..<last.range.lowerBound].components(separatedBy: "\n").last ?? "", rest = head[last.range.upperBound...]
            return !line.contains(/\b(?:static|class|lazy)\b/) && (last.1 == "func" || !rest.contains("="))
        }
        return false
    }

    // the call or list a place is in: its name, where the value there starts, and which one it is
    private static func argument(_ t: Units, _ clean: String, _ at: Int) -> (call: String?, start: Int, position: Int)? {
        var i = at - 1, depth = 0, position = 0, start: Int?
        while i >= 0 {
            if t.is(i, ")") || t.is(i, "]") || t.is(i, "}") { depth += 1 }
            else if t.is(i, "(") || t.is(i, "[") || t.is(i, "{") {
                if depth == 0 { break }
                depth -= 1
            } else if depth == 0, t.is(i, ",") { position += 1; start = start ?? i + 1 }
            i -= 1
        }
        guard i >= 0, !t.is(i, "{") else { return nil }
        let end = i
        while t.is(end, "("), i > 0, let c = t.at(i - 1), c.isLetter || c.isNumber || c == "_" { i -= 1 }
        return (i < end ? clean.slice(utf16: i, end) : nil, start ?? end + 1, position)
    }
}
