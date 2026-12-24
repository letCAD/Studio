import Foundation

// The colours of Swift code in the viewers' editors, as Xcode's: they come from what each name refers to. The model's own
// and letCAD's names are one colour, the system's another, and local variables stay plain. It is worked out from the text
// and the declarations in letCAD and the model's files, without a compiler, so it keeps up with typing and with code that
// doesn't compile yet. What it can't know is a value's type: `.count` of an array looks like letCAD's own `count`.
public enum SwiftColors {
    public enum Kind: String, Codable, Sendable {
        case keyword, number, string, comment, attribute, directive
        case declaredType, declaredName  // where it is declared
        case project, system  // where it is used
    }

    // UTF-16, as NSTextView and JavaScript count. Text without a span is plain
    public struct Span: Codable, Sendable, Equatable {
        public let at, length: Int
        public let kind: Kind
        public init(at: Int, length: Int, kind: Kind) { (self.at, self.length, self.kind) = (at, length, kind) }
    }

    // the names some files declare
    public struct Names: Codable, Sendable, Equatable {
        public var globals: Set<String> = []  // usable on their own
        public var members: Set<String> = []  // after a dot, or called inside the type
        public init() {}
        public func adding(_ other: Names) -> Names {
            var all = self
            all.globals.formUnion(other.globals)
            all.members.formUnion(other.members)
            return all
        }
    }

    // a library's public names, which other packages can use
    public static func library(_ sources: [String]) -> Names {
        var names = Names()
        for source in sources {
            for d in Reader(source, Names()).declared where d.isPublic {
                if d.inType { names.members.insert(d.name) } else { names.globals.insert(d.name) }
            }
        }
        return names
    }

    // the names of the model's own files: a property is used without a dot in its type
    public static func model(_ sources: [String]) -> Names {
        var names = Names()
        for source in sources { names = names.adding(own(Reader(source, Names()).declared)) }
        return names
    }

    // names: letCAD's and the model's other files'. This file's own are read here
    public static func spans(_ text: String, names: Names) -> [Span] {
        let tokens = Lexer.tokens(text)
        let known = names.adding(own(Reader(tokens, Names()).declared))
        return Reader(tokens, known).spans
    }

    private static func own(_ declared: [Reader.Declared]) -> Names {
        var names = Names()
        names.globals = Set(declared.map(\.name))
        names.members = names.globals
        return names
    }

    static let keywords = words("""
        import struct class enum extension protocol func init deinit let var subscript typealias associatedtype return if else guard for in where while \
        repeat switch case default fallthrough try throw throws rethrows do catch defer self Self nil true false private fileprivate internal public \
        static inout continue break is as super await operator precedencegroup
        """)
    // keywords only before another word, or before a brace: also fine as names
    static let modifiers = words("some any open final lazy weak unowned mutating nonmutating override required convenience indirect dynamic async actor package nonisolated")
    static let accessors = words("get set willSet didSet")

    public static let systemGlobals = words("""
        Int Int8 Int16 Int32 Int64 UInt UInt8 UInt16 UInt32 UInt64 Double Float CGFloat Bool String Character Substring Array Dictionary Set Optional \
        Range ClosedRange Void Any AnyObject Never Result Error Codable Encodable Decodable Hashable Equatable Comparable Identifiable CaseIterable \
        Sendable RawRepresentable CustomStringConvertible ExpressibleByFloatLiteral ExpressibleByIntegerLiteral ExpressibleByStringLiteral Sequence \
        Collection Numeric BinaryFloatingPoint BinaryInteger FloatingPoint AdditiveArithmetic SIMD2 SIMD3 SIMD4 Data Date URL UUID \
        CGPoint CGSize CGRect CGVector Measurement Bundle FileManager CommandLine ProcessInfo JSONDecoder JSONEncoder NumberFormatter Task MainActor KeyPath \
        abs min max zip stride print debugPrint precondition preconditionFailure assert assertionFailure fatalError type sequence repeatElement swap \
        sin cos tan asin acos atan atan2 sinh cosh tanh sqrt cbrt pow exp exp2 log log2 log10 hypot floor ceil round trunc fmod fabs remainder
        """)
    static let systemMembers = words("""
        pi infinity nan zero ulp greatestFiniteMagnitude leastNonzeroMagnitude magnitude rounded round truncatingRemainder squareRoot isNaN isFinite \
        up down toNearestOrEven toNearestOrAwayFromZero towardZero awayFromZero isMultiple quotientAndRemainder signum negate \
        count isEmpty first last indices startIndex endIndex map flatMap compactMap filter reduce forEach enumerated sorted sort reversed reverse \
        shuffled joined contains allSatisfy firstIndex lastIndex prefix suffix dropFirst dropLast split append insert remove removeFirst removeLast \
        removeAll min max keys values mapValues union intersection subtracting formUnion description lowercased uppercased hasPrefix hasSuffix \
        trimmingCharacters replacingOccurrences components utf8 utf16 unicodeScalars rawValue allCases hashValue lowerBound upperBound \
        appending randomElement random swapAt index distance arguments path appendingPathComponent deletingLastPathComponent createDirectory \
        fileExists contentsOfDirectory write
        """)

    private static func words(_ list: String) -> Set<String> { Set(list.split(separator: " ").map(String.init)) }
}

// MARK: - the text as tokens

private struct Token {
    enum Kind { case word, number, string, comment, placeholder, mark }
    let kind: Kind
    let at: Int
    let end: Int
    let text: String  // a word or a mark, empty for the others
    let line: Int
    let spaced: Bool  // a space or a line's start before it
}

private struct Lexer {
    let units: [UInt16]
    var tokens: [Token] = []
    var i = 0
    var line = 0
    var gap = true

    static func tokens(_ text: String) -> [Token] {
        var lexer = Lexer(units: Array(text.utf16))
        lexer.code(inString: false)
        return lexer.tokens
    }

    private func at(_ i: Int) -> UInt16 { i < units.count ? units[i] : 0 }
    private func isDigit(_ u: UInt16) -> Bool { u >= 48 && u <= 57 }
    private func isWord(_ u: UInt16) -> Bool { isDigit(u) || (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || u == 95 || u >= 0xAA }

    private mutating func add(_ kind: Token.Kind, from start: Int, line: Int) {
        guard i > start else { return }
        let named = kind == .word || kind == .mark
        tokens.append(Token(kind: kind, at: start, end: i, text: named ? String(decoding: units[start..<i], as: UTF16.self) : "", line: line, spaced: gap))
        gap = false
    }

    // up to the end, or to the ) that closes a string's \(
    private mutating func code(inString: Bool) {
        var depth = 0
        while i < units.count {
            let u = units[i], start = i, startLine = line
            switch u {
            case 10: line += 1; i += 1; gap = true
            case 32, 9, 13: i += 1; gap = true
            case 47 where at(i + 1) == 47:  // //
                while i < units.count, units[i] != 10 { i += 1 }
                add(.comment, from: start, line: startLine)
                gap = true
            case 47 where at(i + 1) == 42:  // /* */, which nest
                var open = 0
                repeat {
                    if at(i) == 47, at(i + 1) == 42 { open += 1; i += 2 }
                    else if at(i) == 42, at(i + 1) == 47 { open -= 1; i += 2 }
                    else { if units[i] == 10 { line += 1 }; i += 1 }
                } while i < units.count && open > 0
                i = min(i, units.count)
                add(.comment, from: start, line: startLine)
                gap = true
            case 34: string(pounds: 0)
            case 35:  // #"raw"#, or #if
                var pounds = 0
                while at(i + pounds) == 35 { pounds += 1 }
                if at(i + pounds) == 34 { string(pounds: pounds) } else { i += 1; add(.mark, from: start, line: startLine) }
            case 60 where at(i + 1) == 35:  // <#placeholder#>
                var end = i + 2
                while end < units.count, units[end] != 10, units[end] != 35 { end += 1 }
                if at(end) == 35, at(end + 1) == 62 { i = end + 2; add(.placeholder, from: start, line: startLine) } else { i += 1; add(.mark, from: start, line: startLine) }
            case 96:  // `name`
                i += 1
                while isWord(at(i)) { i += 1 }
                if at(i) == 96 { i += 1 }
                add(.word, from: start, line: startLine)
            case 36:  // $0
                i += 1
                while isWord(at(i)) { i += 1 }
                add(.placeholder, from: start, line: startLine)
            case _ where isDigit(u):
                number()
                add(.number, from: start, line: startLine)
            case _ where isWord(u):
                while isWord(at(i)) { i += 1 }
                add(.word, from: start, line: startLine)
            case 45 where at(i + 1) == 62:  // ->
                i += 2
                add(.mark, from: start, line: startLine)
            default:
                if inString, u == 40 { depth += 1 }
                if inString, u == 41 {
                    if depth == 0 { return }
                    depth -= 1
                }
                i += 1
                add(.mark, from: start, line: startLine)
            }
        }
    }

    // 12, 1.5, 1e-3, 0xff, 1_000; not the dot of 0...3, nor pair.0.1
    private mutating func number() {
        let hex = at(i) == 48 && at(i + 1) == 120
        func digits() { while isWord(at(i)) { let e = !hex && (at(i) | 32) == 101; i += 1; if e, at(i) == 45 || at(i) == 43, isDigit(at(i + 1)) { i += 1 } } }
        digits()
        let member = !gap && tokens.last?.text == "." && tokens.dropLast().last?.text != "."
        if !member, at(i) == 46, isDigit(at(i + 1)) { i += 1; digits() }
    }

    // each stretch between interpolations is a token, and what is inside \( ) is code
    private mutating func string(pounds: Int) {
        var start = i, startLine = line
        i += pounds
        let long = at(i + 1) == 34 && at(i + 2) == 34
        i += long ? 3 : 1
        let quotes = long ? 3 : 1
        func follows(_ unit: UInt16, _ count: Int, _ from: Int) -> Bool { (0..<count).allSatisfy { at(from + $0) == unit } }
        while i < units.count {
            let u = units[i]
            if u == 10 {
                if !long { break }  // not closed yet
                line += 1
                i += 1
            } else if u == 92, follows(35, pounds, i + 1) {
                if at(i + 1 + pounds) == 40 {
                    add(.string, from: start, line: startLine)
                    let open = i
                    i += 2 + pounds
                    add(.mark, from: open, line: line)  // \(
                    code(inString: true)
                    let close = i
                    if i < units.count { i += 1; add(.mark, from: close, line: line) }
                    (start, startLine) = (i, line)
                } else {
                    i += 1 + pounds
                    if i < units.count, units[i] != 10 { i += 1 }
                }
            } else if follows(34, quotes, i), follows(35, pounds, i + quotes) {
                i += quotes + pounds
                break
            } else {
                i += 1
            }
        }
        i = min(i, units.count)
        add(.string, from: start, line: startLine)
    }
}

// MARK: - what each name is

private struct Reader {
    struct Declared { let name: String, inType: Bool, isPublic: Bool }
    typealias Kind = SwiftColors.Kind

    private struct Frame {
        enum Shape { case file, type, code, call, parameters, group }
        var shape: Shape
        var locals: Set<String> = []
        var pending: [String] = []  // declared by the statement being read, usable after it
        var parameters: [String] = []  // a function's, for its body
        var opensType = false  // the next { is a type's
        var condition = false  // if, while and for: what they declare is for their own block
        var bound: Set<String> = []  // declared earlier in the condition
        var cases = false  // in an enum's `case`, or a switch's
        var declares = false  // in a let or var, where a comma starts another
        var isPublic = false  // this statement
        var allPublic = false  // the type's members are public without saying so
        var publicCases = false  // a public enum's cases are too, its other members say so
        var opensPublic = false
        var opensEnum = false
        var callee: Kind?  // whose labels these are
    }

    let tokens: [Token]
    let names: SwiftColors.Names
    private(set) var spans: [SwiftColors.Span] = []
    private(set) var declared: [Declared] = []
    private var frames = [Frame(shape: .file)]
    private var kinds: [Kind?]

    init(_ text: String, _ names: SwiftColors.Names) { self.init(Lexer.tokens(text), names) }

    init(_ tokens: [Token], _ names: SwiftColors.Names) {
        self.names = names
        let code = tokens.filter { $0.kind != .comment }  // comments are between the others, wherever they are
        self.tokens = code
        kinds = Array(repeating: nil, count: code.count)
        read()
        var all = zip(code, kinds).compactMap { token, kind in kind.map { SwiftColors.Span(at: token.at, length: token.end - token.at, kind: $0) } }
        all += tokens.filter { $0.kind == .comment }.map { .init(at: $0.at, length: $0.end - $0.at, kind: .comment) }
        spans = all.sorted { $0.at < $1.at }
    }

    private func text(_ i: Int) -> String { tokens.indices.contains(i) ? tokens[i].text : "" }
    private func isWord(_ i: Int) -> Bool { tokens.indices.contains(i) && tokens[i].kind == .word }
    private func name(_ i: Int) -> String { text(i).trimmingCharacters(in: ["`"]) }
    private var top: Frame { get { frames[frames.count - 1] } set { frames[frames.count - 1] = newValue } }
    // the block a statement in brackets belongs to
    private var block: Int { frames.lastIndex { [.file, .type, .code].contains($0.shape) } ?? 0 }

    // after a dot, and not the end of 0...size
    private func isMember(_ i: Int) -> Bool { text(i - 1) == "." && text(i - 2) != "." }

    private mutating func endStatement() {
        guard frames.count - 1 == block, !top.condition else { return }
        top.locals.formUnion(top.pending)
        if top.cases { top.parameters = [] }  // an enum case's labels
        (top.pending, top.cases, top.declares, top.isPublic) = ([], false, false, false)
    }

    // a let, var, func or case at i: a property's name is declared, a local variable stays plain
    private mutating func declare(_ i: Int, function: Bool = false) {
        let frame = frames[block]
        guard frame.shape != .code || function else { return frames[block].pending.append(name(i)) }
        kinds[i] = .declaredName
        declared.append(Declared(name: name(i), inType: frame.shape != .file, isPublic: frame.isPublic || frame.allPublic))
    }

    private mutating func read() {
        for i in tokens.indices {
            let token = tokens[i]
            // a line that goes on with a dot, or after a comma, is the same statement
            if i > 0, token.line > tokens[i - 1].line, token.text != ".", ![",", "="].contains(text(i - 1)) { endStatement() }
            switch token.kind {
            case .number: kinds[i] = isMember(i) ? nil : .number  // not pair.0
            case .string: kinds[i] = .string
            case .mark: mark(i)
            case .word: word(i)
            case .comment, .placeholder: break
            }
        }
    }

    private mutating func mark(_ i: Int) {
        switch tokens[i].text {
        case "{":
            // a trailing closure in a condition's brackets isn't its block
            var frame = Frame(shape: top.opensType ? .type : .code)
            if top.opensType {
                frame.publicCases = top.opensPublic && top.opensEnum
                frame.allPublic = top.opensPublic && !top.opensEnum
                (top.opensType, top.opensPublic) = (false, false)
            } else {
                if top.condition {
                    frame.locals = top.bound.union(top.pending)
                    (top.pending, top.bound, top.condition) = ([], [], false)
                }
                frame.locals.formUnion(top.parameters)
                top.parameters = []
                frame.locals.formUnion(closureParameters(i))
            }
            frames.append(frame)
        case "}":
            while frames.count > 1, ![.type, .code].contains(top.shape) { frames.removeLast() }  // brackets not closed yet
            if frames.count > 1 { frames.removeLast() }
        case "(", "\\(":
            var frame = Frame(shape: .group)
            if isParameterList(i) { frame.shape = .parameters }
            else if isWord(i - 1), !tokens[i].spaced { frame.shape = .call; frame.callee = kinds[i - 1] == .keyword ? .project : kinds[i - 1] }
            frames.append(frame)
        case "[": frames.append(Frame(shape: .group))
        case ")", "]": if frames.count > 1, ![.type, .code].contains(top.shape) { frames.removeLast() }
        case ";": endStatement()
        case ",":
            guard frames.count - 1 == block, top.condition else { return }
            top.bound.formUnion(top.pending)  // `if let a, a > 2`
            top.pending = []
        case ":":
            if frames.count - 1 == block, top.cases, top.shape == .code { endStatement() }
        default: break
        }
    }

    // the ( after `func name`, `func name<T>`, `init`, `init?` or an enum's case
    private func isParameterList(_ i: Int) -> Bool {
        var j = i - 1
        if ["?", "!"].contains(text(j)) { j -= 1 }
        if text(j) == ">" { while j > 0, text(j) != "<" { j -= 1 }; j -= 1 }
        if ["init", "subscript"].contains(text(j)) { return text(j - 1) != "." }
        return text(j - 1) == "func" || (frames[block].cases && frames[block].shape == .type && isWord(j) && kinds[j] == .declaredName)
    }

    // `{ a, b in`, `{ (a: Int, b) -> Int in`
    private func closureParameters(_ open: Int) -> [String] {
        var found: [String] = [], type = false, brackets = 0
        for i in open + 1..<max(open + 1, min(tokens.count, open + 60)) {
            let t = text(i)
            if t == "in" { return found }
            switch t {
            case ":", "->": type = true
            case ",": if brackets == 0 { type = false }
            case "[": brackets += 1
            case "]": brackets -= 1
            case "(", ")", "?", "<", ">", ".", "@", "&": break
            default:
                guard isWord(i), !SwiftColors.keywords.contains(t) || t == "inout" || t == "self" else { return [] }
                if !type, t != "_", t != "self" { found.append(name(i)) }
            }
        }
        return []
    }

    private mutating func word(_ i: Int) {
        let t = name(i), quoted = text(i).hasPrefix("`")
        let before = text(i - 1), after = text(i + 1)

        if before == "@" { kinds[i] = known(t) ?? .attribute; kinds[i - 1] = kinds[i]; return }
        if before == "#", !tokens[i].spaced { kinds[i] = .directive; kinds[i - 1] = .directive; return }
        if t == "_" { return }
        // a label, also one spelled as a keyword
        if [.call, .group].contains(top.shape), after == ":", ["(", ",", "\\("].contains(before) { return kinds[i] = top.callee }
        let start = text(i - 2) == "@" ? i - 3 : i - 1  // `(@Builder content: …`
        if top.shape == .parameters, ["(", ","].contains(text(start)) || (isWord(i - 1) && ["(", ","].contains(text(i - 2))) {
            let second = !["(", ","].contains(text(start))
            guard after == ":" || (!second && isWord(i + 1)) else { return kinds[i] = known(t) }  // case circle(Double)
            if !second { kinds[i] = .declaredName }
            if after == ":" { frames[block].parameters.append(t) }
            return
        }
        if isMember(i) {
            // a member in neither list is taken for another package's, such as OCCTSwift
            let system = SwiftColors.systemMembers.contains(t) || SwiftColors.systemGlobals.contains(t)
            if !quoted, ["init", "self", "Type"].contains(t) { kinds[i] = .keyword }
            else { kinds[i] = system && !names.members.contains(t) && !names.globals.contains(t) ? .system : .project }
            return
        }
        // where a name is declared
        switch before {
        case "struct", "enum", "protocol", "class", "actor", "typealias", "associatedtype":
            guard before != "class" || !["func", "var", "let"].contains(t) else { break }
            guard kinds[i - 1] == .keyword else { break }
            kinds[i] = .declaredType
            declared.append(Declared(name: t, inType: false, isPublic: frames[block].isPublic || frames[block].allPublic))
            frames[block].opensType = before != "typealias" && before != "associatedtype"
            frames[block].opensEnum = before == "enum"
            frames[block].opensPublic = ["protocol", "enum"].contains(before) && frames[block].isPublic
            return
        case "func": return declare(i, function: true)
        case "import": return
        case "let", "var": return declare(i)
        case "case" where frames[block].shape == .type: return declare(i)
        default: break
        }
        if inPattern(i) || followsComma(i) { return declare(i) }
        if !quoted, isKeyword(i, t, after) {
            kinds[i] = .keyword
            return keyword(i, t)
        }
        kinds[i] = known(t, called: after == "(" || after == "{")
    }

    // `let (a, b) =`, `for a in`, `for (a, b) in`
    private func inPattern(_ i: Int) -> Bool {
        guard top.shape == .group || text(i - 1) == "for" else { return false }
        if text(i - 1) == "for" { return !SwiftColors.keywords.contains(text(i)) }
        guard ["(", ","].contains(text(i - 1)), [")", ","].contains(text(i + 1)) else { return false }
        var j = i - 1
        while j > 0, text(j) != "(" { j -= 1 }
        return ["let", "var", "for"].contains(text(j - 1))
    }

    // `case small, large`, `let a = 1, b = 2`
    private func followsComma(_ i: Int) -> Bool {
        guard text(i - 1) == ",", frames.count - 1 == block, !top.condition else { return false }
        return top.cases ? top.shape == .type : top.declares && ["=", ":"].contains(text(i + 1))
    }

    private func isKeyword(_ i: Int, _ t: String, _ after: String) -> Bool {
        if SwiftColors.keywords.contains(t) { return true }
        if SwiftColors.modifiers.contains(t) { return (isWord(i + 1) && tokens[i + 1].line == tokens[i].line) || (t == "async" && after == "->") }
        if SwiftColors.accessors.contains(t) { return ["{", "}"].contains(after) || SwiftColors.accessors.contains(after) }
        return false
    }

    private mutating func keyword(_ i: Int, _ t: String) {
        let b = block
        switch t {
        case "public", "open": frames[b].isPublic = true
        case "extension":
            frames[b].opensType = true
            frames[b].opensEnum = false
            frames[b].opensPublic = frames[b].isPublic
        case "while" where text(i - 1) == "}" && tokens[i - 1].line == tokens[i].line: break  // repeat { } while
        case "if", "while", "for": if frames.count - 1 == b { top.condition = true }
        case "let", "var": frames[b].declares = true
        case "case":
            frames[b].cases = true
            if frames[b].publicCases { frames[b].isPublic = true }
        case "func", "init", "subscript": frames[b].parameters = []
        default: break
        }
    }

    private func known(_ t: String, called: Bool = false) -> Kind? {
        if frames.contains(where: { $0.locals.contains(t) || $0.bound.contains(t) }) { return nil }
        if names.globals.contains(t) { return .project }
        if SwiftColors.systemGlobals.contains(t) { return .system }
        if t.first?.isUppercase == true { return .project }  // a type of another package
        return called && names.members.contains(t) ? .project : nil
    }
}
