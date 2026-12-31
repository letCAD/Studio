import Foundation

// The numbers written in the model's code, for the instant preview of an edit that only changes them, like `.fillet(3)`
// to `.fillet(4)`. A second copy of the model is compiled with every such number asked for by its place in the code
// (as Xcode's previews do), so the running program can be told new ones and describes the model again, without a compile.
// It follows a number wherever the code takes it: through formulas, loops and other parts' sizes.
// The viewer builds the model with that program too when only numbers changed, so a constant doesn't wait for the compile
// A `true` or `false` given to a property or an argument's default, `var round = true`, is told the same way, and so is the
// case of an enum that is a size, `var tabs = Tabs.futures`

// one file, read as Swift enough to find its numbers
public struct NumberCode: Sendable, Equatable {
    public struct Number: Sendable, Equatable {
        public let range: Range<Int>  // in UTF-8
        public let text: String  // "-0.4", with its sign when it's its own; or "true"; or "futures", an enum's case
        var cases: String? = nil  // the enum's, as a dictionary by name
        var isBool: Bool { text == "true" || text == "false" }
        var isNumber: Bool { !isBool && cases == nil }
        var isDecimal: Bool { isNumber && text.contains { ".eE".contains($0) } }
        public let live: Bool  // false where the running program can't be told another: patterns, attributes, values made only once
        let once: Bool  // a value made only once, so only a program that has just started can be told another
    }
    public private(set) var numbers: [Number] = []
    private var rest = ""  // the code without them, its comments, its colours and how it's spaced
    private var openings: [Int] = []  // where each "(" of the code is, in UTF-8
    private var wholeIsDouble = false  // `7` is a Double as `7.0` is, so one can be told for the other
    private var bytes: [UInt8] = []

    // enums: the sizes in it that hold one
    init(_ text: String, enums: [EnumSize] = []) {
        bytes = Array(text.utf8)
        wholeIsDouble = text.contains(letCADImport) && !text.contains("IntegerLiteralType")
        read(Dictionary(enums.map { ($0.written.lowerBound, $0) }, uniquingKeysWith: { a, _ in a }))
    }

    // whether a program told the new code's numbers makes what the new code would. Where `7` is an Int, `7.0` for it is another type
    func keepsTypes(in new: NumberCode) -> Bool {
        wholeIsDouble && new.wholeIsDouble || zip(numbers, new.numbers).allSatisfy { !$0.isNumber || $0.isDecimal == $1.isDecimal }
    }

    // the numbers that are others in the new code, by their place among this file's, nil when anything else changed
    // fresh: for a program started for them, which hasn't made any value yet
    public func changes(to new: NumberCode, fresh: Bool = false) -> [Int: String]? {
        guard rest == new.rest, numbers.count == new.numbers.count else { return nil }
        var out: [Int: String] = [:]
        for (i, (a, b)) in zip(numbers, new.numbers).enumerated() where a.text != b.text {
            guard a.live || (fresh && a.once), b.live || (fresh && b.once) else { return nil }
            out[i] = b.text
        }
        return out
    }

    // the code with its live numbers asked for, the first one as number `first`. Lines stay where they are
    func asking(from first: Int) -> String {
        var out: [UInt8] = []
        var at = 0
        for (i, number) in numbers.enumerated() where number.live || number.once {
            out += bytes[at..<number.range.lowerBound]
            out += Array(Self.question(number, first + i).utf8) + bytes[number.range] + [UInt8(ascii: ")")]
            at = number.range.upperBound
        }
        return String(decoding: out + bytes[at...], as: UTF8.self)
    }

    private static func question(_ number: Number, _ place: Int) -> String {
        if let cases = number.cases { return "code2cadCase(\(place), \(cases), " }
        return "\(number.isBool ? "code2cadFlag" : number.isDecimal ? "code2cadDecimal" : "code2cadWhole")(\(place), "
    }

    // Where a "(" that `asking` has at a line and column is in the new code, which differs only in numbers, spacing and
    // comments. Both from 1, in UTF-8, as `#line` and `#column` count
    func place(line: Int, column: Int, asking first: Int, in new: NumberCode) -> (line: Int, column: Int)? {
        guard openings.count == new.openings.count else { return nil }
        let starts = [0] + bytes.indices.filter { bytes[$0] == 10 }.map { $0 + 1 }
        guard starts.indices.contains(line - 1) else { return nil }
        var at = starts[line - 1] + column - 1
        for (i, number) in numbers.enumerated() where number.range.lowerBound >= starts[line - 1] && (number.live || number.once) {
            guard number.range.lowerBound < at else { break }
            at -= Self.question(number, first + i).utf8.count + 1
        }
        guard let n = openings.firstIndex(of: at) else { return nil }
        let before = new.bytes[..<new.openings[n]]
        return (before.count { $0 == 10 } + 1, before.count - (before.lastIndex(of: 10).map { $0 + 1 } ?? 0) + 1)
    }

    // MARK: - reading

    // what is inside a pair of braces
    private struct Level {
        var frozen = false  // in a value made only once
        var isStatic = false, staticNext = false, assigned = false, pattern = false
        var parentheses = 0
    }

    private static let declarations: Set<String> = ["var", "let", "func", "init", "struct", "enum", "extension", "class", "actor", "protocol", "subscript", "typealias", "import"]
    private static let directives: Set<String> = ["if", "elseif", "available", "unavailable", "sourceLocation"]

    private mutating func read(_ enums: [Int: EnumSize]) {
        var levels = [Level()]
        var kept: [UInt8] = []
        var directive = false  // until the end of the line
        var i = 0
        let end = bytes.count
        func byte(_ at: Int) -> UInt8 { at >= 0 && at < end ? bytes[at] : 0 }
        func digit(_ b: UInt8) -> Bool { b >= 48 && b <= 57 }
        func word(_ b: UInt8) -> Bool { digit(b) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95 || b >= 128 }
        func space(_ b: UInt8) -> Bool { b == 32 || b == 9 || b == 10 || b == 13 }
        // a gap is one space or one new line, however wide
        func gap(_ newline: Bool) {
            if kept.last == 10 { return }
            if kept.last == 32 { kept.removeLast() }
            kept.append(newline ? 10 : 32)
        }
        while i < end {
            let c = bytes[i]
            if let size = enums[i] {
                let level = levels[levels.count - 1]
                let cases = "[" + size.names.map { "\"\($0)\": \(size.type).\($0)" }.joined(separator: ", ") + "]"
                numbers.append(Number(range: size.written, text: size.name, cases: cases, live: !level.frozen, once: level.frozen))
                kept += bytes[i..<size.written.upperBound - size.name.utf8.count] + [3]
                i = size.written.upperBound
            } else if space(c) {
                if c == 10 {
                    directive = false
                    if levels[levels.count - 1].parentheses == 0 { levels[levels.count - 1].pattern = false }
                }
                gap(c == 10)
                i += 1
            } else if c == UInt8(ascii: "/"), byte(i + 1) == UInt8(ascii: "/") {
                while i < end, bytes[i] != 10 { i += 1 }
                gap(false)
            } else if c == UInt8(ascii: "/"), byte(i + 1) == UInt8(ascii: "*") {
                var depth = 0
                repeat {
                    if byte(i) == UInt8(ascii: "/"), byte(i + 1) == UInt8(ascii: "*") { depth += 1; i += 2 }
                    else if byte(i) == UInt8(ascii: "*"), byte(i + 1) == UInt8(ascii: "/") { depth -= 1; i += 2 }
                    else { i += 1 }
                } while depth > 0 && i < end
                i = min(i, end)
                gap(false)
            } else if let after = Self.string(bytes, i) {
                let text = bytes[i..<after]
                // colours are repainted without a build, so another one isn't another model
                kept += text.count == 9 && byte(i + 1) == UInt8(ascii: "#") ? Array("\"#\"".utf8) : Array(text)
                i = after
            } else if c == UInt8(ascii: "#") || c == UInt8(ascii: "@") {
                var j = i + 1
                while j < end, word(bytes[j]) { j += 1 }
                if Self.directives.contains(String(decoding: bytes[(i + 1)..<j], as: UTF8.self)) { directive = true }
                kept += bytes[i..<j]
                i = j
            } else if digit(c) || (c == UInt8(ascii: "-") && digit(byte(i + 1)) && (i == 0 || space(byte(i - 1)) || "([{,;:".utf8.contains(byte(i - 1)))) {
                let (after, plain) = number(i, digit, word)
                let level = levels[levels.count - 1]
                let once = level.frozen || (level.assigned && (levels.count == 1 || level.isStatic)), fixed = level.pattern || directive
                if plain {
                    let text = String(decoding: bytes[i..<after], as: UTF8.self).replacingOccurrences(of: "_", with: "")
                    numbers.append(Number(range: i..<after, text: text, live: !once && !fixed, once: once && !fixed))
                    kept.append(1)
                } else {
                    kept += bytes[i..<after]
                }
                i = after
            } else if word(c) || c == UInt8(ascii: "$") || (c == UInt8(ascii: ".") && digit(byte(i + 1)) && byte(i - 1) != UInt8(ascii: ".")) {
                // a word, $0, or .0 of a tuple
                var j = i + 1
                while j < end, word(bytes[j]) { j += 1 }
                let name = String(decoding: bytes[i..<j], as: UTF8.self)
                if byte(i - 1) != UInt8(ascii: "."), levels[levels.count - 1].parentheses == 0 {
                    let n = levels.count - 1
                    if name == "static" { levels[n].staticNext = true }
                    if name == "case" { levels[n].pattern = true }
                    if Self.declarations.contains(name) {
                        (levels[n].isStatic, levels[n].staticNext, levels[n].assigned) = (levels[n].staticNext, false, false)
                    }
                }
                // only right after a `=`: Swift reads some others itself, like the one of `while true`
                if name == "true" || name == "false", kept.last(where: { !space($0) }) == UInt8(ascii: "=") {
                    let level = levels[levels.count - 1]
                    let once = level.frozen || (level.assigned && (levels.count == 1 || level.isStatic)), fixed = level.pattern || directive
                    numbers.append(Number(range: i..<j, text: name, live: !once && !fixed, once: once && !fixed))
                    kept.append(2)
                } else {
                    kept += bytes[i..<j]
                }
                i = j
            } else {
                let n = levels.count - 1
                switch c {
                case UInt8(ascii: "("), UInt8(ascii: "["):
                    levels[n].parentheses += 1
                    if c == UInt8(ascii: "(") { openings.append(i) }
                case UInt8(ascii: ")"), UInt8(ascii: "]"): levels[n].parentheses = max(0, levels[n].parentheses - 1)
                case UInt8(ascii: ":") where levels[n].parentheses == 0: levels[n].pattern = false
                case UInt8(ascii: "=") where levels[n].parentheses == 0 && !"=<>!+-*/%~&|^".utf8.contains(byte(i - 1)) && byte(i + 1) != c:
                    levels[n].assigned = true
                case UInt8(ascii: "{"):
                    levels[n].pattern = false
                    levels.append(Level(frozen: levels[n].frozen || (levels[n].assigned && (n == 0 || levels[n].isStatic))))
                case UInt8(ascii: "}") where levels.count > 1: levels.removeLast()
                default: break
                }
                kept.append(c)
                i += 1
            }
        }
        while let last = kept.last, space(last) { kept.removeLast() }
        rest = String(decoding: kept.drop(while: space), as: UTF8.self)
    }

    // where the number ends, and whether it's one that can be told: 0xff isn't, nor is 3.mm
    private func number(_ from: Int, _ digit: (UInt8) -> Bool, _ word: (UInt8) -> Bool) -> (Int, Bool) {
        func byte(_ at: Int) -> UInt8 { at < bytes.count ? bytes[at] : 0 }
        func digits(_ at: Int) -> Int {
            var j = at
            while digit(byte(j)) || byte(j) == UInt8(ascii: "_") { j += 1 }
            return j
        }
        var j = digits(from + (bytes[from] == UInt8(ascii: "-") ? 1 : 0))
        if byte(j) == UInt8(ascii: "."), digit(byte(j + 1)) { j = digits(j + 1) }
        if byte(j) == UInt8(ascii: "e") || byte(j) == UInt8(ascii: "E") {
            let sign = byte(j + 1) == UInt8(ascii: "-") || byte(j + 1) == UInt8(ascii: "+") ? 1 : 0
            if digit(byte(j + 1 + sign)) { j = digits(j + 1 + sign) }
        }
        if word(byte(j)) {
            while word(byte(j)) || (byte(j) == UInt8(ascii: ".") && word(byte(j + 1))) { j += 1 }
            return (j, false)
        }
        return (j, !(byte(j) == UInt8(ascii: ".") && word(byte(j + 1))))
    }

    // where the string that starts here ends, with what is interpolated in it; nil when none starts here
    private static func string(_ bytes: [UInt8], _ from: Int) -> Int? {
        let quote = UInt8(ascii: "\""), hash = UInt8(ascii: "#")
        func byte(_ at: Int) -> UInt8 { at < bytes.count ? bytes[at] : 0 }
        var i = from
        while byte(i) == hash { i += 1 }
        let hashes = i - from
        guard byte(i) == quote else { return nil }
        let quotes = byte(i + 1) == quote && byte(i + 2) == quote ? 3 : 1
        i += quotes
        while i < bytes.count {
            if byte(i) == quote, (0..<quotes).allSatisfy({ byte(i + $0) == quote }), (0..<hashes).allSatisfy({ byte(i + quotes + $0) == hash }) { return i + quotes + hashes }
            if quotes == 1, byte(i) == 10 { return i }  // not closed yet
            if byte(i) == UInt8(ascii: "\\"), (0..<hashes).allSatisfy({ byte(i + 1 + $0) == hash }) {
                i += 1 + hashes
                guard byte(i) == UInt8(ascii: "(") else { i += 1; continue }
                var depth = 0
                repeat {
                    if let after = string(bytes, i) { i = after; continue }
                    if byte(i) == UInt8(ascii: "(") { depth += 1 } else if byte(i) == UInt8(ascii: ")") { depth -= 1 }
                    i += 1
                } while depth > 0 && i < bytes.count
                continue
            }
            i += 1
        }
        return bytes.count
    }
}

// every file of a model
public struct LiveCode: Sendable, Equatable {
    public let files: [String: NumberCode]

    // texts: the model's files by name; main.swift isn't part of the model, nor is anything that isn't Swift
    public init(_ texts: [String: String]) {
        let texts = texts.filter { $0.key.hasSuffix(".swift") && $0.key != "main.swift" }, enums = EnumSize.find(in: texts)
        files = Dictionary(uniqueKeysWithValues: texts.map { ($0, NumberCode($1, enums: enums[$0] ?? [])) })
    }

    // the numbers that are others in the new code, by their place among all the files', nil when anything else changed
    public func changes(to new: LiveCode, fresh: Bool = false) -> [Int: String]? {
        guard files.count == new.files.count else { return nil }
        var out: [Int: String] = [:]
        var first = 0
        for (name, file) in files.sorted(by: { $0.key < $1.key }) {
            guard let other = new.files[name], let changed = file.changes(to: other, fresh: fresh) else { return nil }
            for (i, text) in changed { out[first + i] = text }
            first += file.numbers.count
        }
        return out
    }

    // what a program that has just started is told to build the new code, nil when it can't be
    public func numbers(toBuild new: LiveCode) -> [Int: String]? {
        guard let out = changes(to: new, fresh: true), files.allSatisfy({ name, file in new.files[name].map(file.keepsTypes) == true }) else { return nil }
        return out
    }

    // where a call that the program made of this code says it's at, like the `.color(` of a part, is in the new code
    public func place(_ name: String, line: Int, column: Int, in new: LiveCode) -> (line: Int, column: Int)? {
        guard let file = files[name], let other = new.files[name] else { return nil }
        let first = files.filter { $0.key < name }.reduce(0) { $0 + $1.value.numbers.count }
        return file.place(line: line, column: column, asking: first, in: other)
    }

    // the files with their numbers asked for
    func asking() -> [String: String] {
        var out: [String: String] = [:]
        var first = 0
        for (name, file) in files.sorted(by: { $0.key < $1.key }) {
            out[name] = file.asking(from: first)
            first += file.numbers.count
        }
        return out
    }

    // what they ask, compiled with them. A number keeps the type the code gives it: a whole one can't be told 3.5, which is
    // noted, so the preview isn't shown
    static let answers = """
    // generated by code2CAD, changes are overwritten
    nonisolated(unsafe) var code2cadNumbers: [Int: String] = [:]
    nonisolated(unsafe) var code2cadMissed = false

    func code2cadWhole<T: ExpressibleByIntegerLiteral>(_ place: Int, _ written: T) -> T {
        guard !code2cadNumbers.isEmpty, let text = code2cadNumbers[place] else { return written }
        return code2cadTold(text, written)
    }

    func code2cadDecimal<T: ExpressibleByFloatLiteral>(_ place: Int, _ written: T) -> T {
        guard !code2cadNumbers.isEmpty, let text = code2cadNumbers[place] else { return written }
        return code2cadTold(text, written)
    }

    func code2cadCase<T>(_ place: Int, _ cases: @autoclosure () -> [String: T], _ written: T) -> T {
        guard !code2cadNumbers.isEmpty, let name = code2cadNumbers[place] else { return written }
        if let told = cases()[name] { return told }
        code2cadMissed = true
        return written
    }

    func code2cadFlag<T: ExpressibleByBooleanLiteral>(_ place: Int, _ written: T) -> T {
        guard !code2cadNumbers.isEmpty, let text = code2cadNumbers[place] else { return written }
        if let told = (text == "true") as? T { return told }
        code2cadMissed = true
        return written
    }

    private func code2cadTold<T>(_ text: String, _ written: T) -> T {
        if let type = T.self as? any ExpressibleByFloatLiteral.Type, let value = Double(text), let told = decimal(type, value) as? T { return told }
        if let type = T.self as? any ExpressibleByIntegerLiteral.Type, let value = Int(text), let told = whole(type, value) as? T { return told }
        code2cadMissed = true
        return written
    }

    private func decimal<T: ExpressibleByFloatLiteral>(_ type: T.Type, _ value: Double) -> Any? {
        guard let literal = T.FloatLiteralType.self as? any BinaryFloatingPoint.Type else { return nil }
        return (literal.init(value) as? T.FloatLiteralType).map { T(floatLiteral: $0) }
    }

    private func whole<T: ExpressibleByIntegerLiteral>(_ type: T.Type, _ value: Int) -> Any? {
        guard let literal = T.IntegerLiteralType.self as? any FixedWidthInteger.Type else { return nil }
        return (literal.init(exactly: value) as? T.IntegerLiteralType).map { T(integerLiteral: $0) }
    }

    """
}
