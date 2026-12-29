import Foundation
import StudioCore
import SwiftParser
import SwiftSyntax

// The code of a sketch drawn by rules, `Outline { … }`: the names behind its sizes, what its sides are called, and a rule
// added to it. LetCAD says where each side and rule is written. Nothing is written here, the answer is the edit
public func readOutline(_ asked: OutlineRequest) -> OutlineAnswer {
    let code = OutlineCode(asked)
    guard let add = asked.add else { return OutlineAnswer(read: code.read()) }
    do { return OutlineAnswer(added: try code.add(add)) } catch let refusal as Refusal { return OutlineAnswer(problem: refusal.text) } catch {
        return OutlineAnswer(problem: "\(error)")
    }
}

private struct OutlineCode {
    // `Line("base")` or `Arc("bend", r: 4)`
    private struct Made {
        let file: Int
        let call: FunctionCallExprSyntax
        let called: String?
    }

    let asked: OutlineRequest
    let names: SwiftNames
    private let lines: [Lines]
    private let made: [Made?]

    init(_ asked: OutlineRequest) {
        self.asked = asked
        names = SwiftNames(asked.code.map { ($0.path, $0.text) }, module: asked.module)
        lines = asked.code.map { Lines($0.text) }
        made = asked.sides.map { [names, lines] in Self.made(at: $0.at, names, lines) }
    }

    func read() -> OutlineAnswer.Read {
        let sides = made.map { side in
            guard let side else { return OutlineAnswer.Side() }
            let radius = side.call.arguments.first { $0.label?.text == "r" }.flatMap { size([$0.expression], side.file) }
            return OutlineAnswer.Side(called: side.called, radius: radius)
        }
        var read = OutlineAnswer.Read(sides: sides, rules: asked.rules.map { $0.flatMap(across) })
        for (i, side) in made.enumerated() where side?.called == nil {
            guard let first = newName(i, taken: []), let second = newName(i, taken: [first]) else { continue }
            read.sides[i].free = [first, second]
        }
        return read
    }

    // MARK: - places

    private static func fileName(_ path: String) -> String { (path as NSString).lastPathComponent }

    private static func token(at place: OutlineRequest.Place, _ names: SwiftNames, _ lines: [Lines]) -> (file: Int, at: Int, token: TokenSyntax)? {
        guard let file = names.files.firstIndex(where: { fileName($0.path) == place.file }),
            let at = lines[file].offset(line: place.line, column: place.column),
            let token = names.files[file].tree.token(at: AbsolutePosition(utf8Offset: at))
        else { return nil }
        return (file, at, token)
    }

    private static func made(at place: OutlineRequest.Place, _ names: SwiftNames, _ lines: [Lines]) -> Made? {
        guard let (file, at, token) = token(at: place, names, lines) else { return nil }
        for node in sequence(first: Syntax(token), next: \.parent) {
            guard let call = node.as(FunctionCallExprSyntax.self), start(call) == at || call.leftParen.map(start) == at else { continue }
            let type = call.calledExpression.as(DeclReferenceExprSyntax.self) ?? call.calledExpression.as(MemberAccessExprSyntax.self)?.declName
            guard ["Line", "Arc"].contains(type?.baseName.text) else { return nil }
            let binding = call.parent?.as(InitializerClauseSyntax.self)?.parent?.as(PatternBindingSyntax.self)
            return Made(file: file, call: call, called: binding?.pattern.as(IdentifierPatternSyntax.self)?.identifier.text)
        }
        return nil
    }

    private func place(_ file: Int, _ at: Int, old: String? = nil) -> OutlineAnswer.Place {
        let (line, column) = lines[file].place(at)
        return .init(file: Self.fileName(names.files[file].path), line: line, column: old == nil ? nil : column, old: old)
    }

    // MARK: - the names behind the sizes

    // what a rule has across from its side: `depth` in `base.length == depth`. Nothing when both or none are about a side
    private func across(_ place: OutlineRequest.Place) -> OutlineAnswer.Size? {
        guard let (file, at, token) = Self.token(at: place, names, lines),
            let item = sequence(first: Syntax(token), next: \.parent).lazy.compactMap({ $0.as(CodeBlockItemSyntax.self) }).first, start(item) == at,
            let parts = item.item.as(SequenceExprSyntax.self)?.elements.map({ $0 })
        else { return nil }
        let halves = parts.split(omittingEmptySubsequences: false) { $0.as(BinaryOperatorExprSyntax.self)?.operator.text == "==" }.map(Array.init)
        guard halves.count == 2, isDrawn(halves[0]) != isDrawn(halves[1]) else { return nil }
        return size(isDrawn(halves[0]) ? halves[1] : halves[0], file)
    }

    // it is about a side: `base.length`
    private func isDrawn(_ expression: [ExprSyntax]) -> Bool {
        let called = Set(made.compactMap { $0?.called })
        return references(expression).contains { called.contains($0.baseName.text) && Self.member(of: $0)?.base?.id == $0.id }
    }

    private func references(_ expression: [ExprSyntax]) -> [DeclReferenceExprSyntax] {
        expression.flatMap { $0.tokens(viewMode: .sourceAccurate) }.compactMap { $0.parent?.as(DeclReferenceExprSyntax.self) }
    }

    // `x.y` that this is one of the two of
    private static func member(of name: DeclReferenceExprSyntax) -> MemberAccessExprSyntax? { name.parent?.as(MemberAccessExprSyntax.self) }

    private enum Use { case size(ofSelf: Bool), partOf, other }

    // A name of its own, `wall` or `self.wall`; one with more after it, `pipe.outer`; or what isn't a size of the model:
    // a function, `.pi`, `Double.pi`
    private func use(_ name: DeclReferenceExprSyntax) -> Use {
        var whole = ExprSyntax(name), ofSelf = false
        if let access = Self.member(of: name) {
            if access.base?.id == name.id { return ["self", "Double"].contains(name.baseName.text) ? .other : .partOf }
            guard access.base?.as(DeclReferenceExprSyntax.self)?.baseName.text == "self" else { return .other }
            (whole, ofSelf) = (ExprSyntax(access), true)
        }
        if whole.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.id == whole.id { return .other }
        return whole.parent?.as(MemberAccessExprSyntax.self)?.base?.id == whole.id ? .partOf : .size(ofSelf: ofSelf)
    }

    // without its comments and `self.`
    private func size(_ expression: [ExprSyntax], _ file: Int) -> OutlineAnswer.Size? {
        guard let first = expression.first else { return nil }
        let line = place(file, start(first))
        if expression.count == 1, let number = number(first, file) { return .init(line: line, number: number) }
        let hasName = references(expression).contains { if case .other = use($0) { false } else { true } }
        guard hasName else { return nil }

        var pieces: [OutlineAnswer.Piece] = [], text = "", isSpaced = false
        for token in expression.flatMap({ $0.tokens(viewMode: .sourceAccurate) }) {
            if (isSpaced || token.leadingTrivia.contains(where: \.isWhitespace)), !(text.isEmpty && pieces.isEmpty) { text += " " }
            isSpaced = token.trailingTrivia.contains(where: \.isWhitespace)
            if isSelf(token) { continue }
            guard let name = token.parent?.as(DeclReferenceExprSyntax.self), case .size(let ofSelf) = use(name) else {
                text += token.text
                continue
            }
            if !text.isEmpty { pieces.append(.init(text: text)) }
            text = ""
            pieces.append(.init(text: token.text, name: token.text, at: declared(token, ofSelf: ofSelf)))
        }
        if !text.isEmpty { pieces.append(.init(text: text)) }
        return .init(line: line, pieces: pieces)
    }

    // the `self` of `self.wall`, and its point
    private func isSelf(_ token: TokenSyntax) -> Bool {
        let access = token.parent?.as(MemberAccessExprSyntax.self) ?? token.parent?.parent?.as(MemberAccessExprSyntax.self)
        guard let base = access?.base?.as(DeclReferenceExprSyntax.self), base.baseName.text == "self" else { return false }
        return token == base.baseName || token == access?.period
    }

    // one the page can type another in place of: digits, without a sign or `_`
    private func number(_ expression: ExprSyntax, _ file: Int) -> OutlineAnswer.Place? {
        guard expression.is(IntegerLiteralExprSyntax.self) || expression.is(FloatLiteralExprSyntax.self) else { return nil }
        let text = expression.trimmedDescription
        return text.wholeMatch(of: /[0-9]+(\.[0-9]+)?/) == nil ? nil : place(file, start(expression), old: text)
    }

    // Where the name is declared, as Swift looks it up: with its number, or only the line when it's worked out from others
    private func declared(_ token: TokenSyntax, ofSelf: Bool) -> OutlineAnswer.Place? {
        let all = names.declarations(of: SwiftNames.plain(token)).filter { !$0.isType }
        let members = all.filter { if case .type = $0.scope { true } else { false } }
        let scope = names.nearest(Syntax(token), in: Set((ofSelf ? members : all).map(\.scope)))
        // else a type gets it from a protocol: clear when only one thing outside the functions has the name
        let found = scope.map { scope in all.filter { $0.scope == scope } } ?? all.filter { if case .node = $0.scope { false } else { true } }
        guard found.count == 1, let it = found.first else { return nil }
        let value = it.token.parent?.parent?.as(PatternBindingSyntax.self)?.initializer?.value
        return value.flatMap { number($0, it.file) } ?? place(it.file, start(it.token))
    }

    // MARK: - a name for a side

    // `Line("small end")` can become `let smallEnd = Line("small end")`. Nothing for one made in a list or a longer line
    private func newName(_ side: Int, taken: Set<String>) -> String? {
        guard let made = made[side], made.call.parent?.is(CodeBlockItemSyntax.self) == true else { return nil }
        let kind = asked.sides[side].kind
        let words = asked.sides[side].name.precomposedStringWithCanonicalMapping.split { !$0.unicodeScalars.allSatisfy(Self.isInNames) }
        var name = words.enumerated().map { i, word in (i == 0 ? word.prefix(1).lowercased() : word.prefix(1).uppercased()) + word.dropFirst() }.joined()
        if name.first?.isNumber != false { name = kind + name }
        let used = names.files[made.file].tree.tokens(viewMode: .sourceAccurate).reduce(into: taken) { used, token in
            if case .identifier = token.tokenKind { used.insert(SwiftNames.plain(token)) }
        }
        return (1...).lazy.map { $0 == 1 ? name : "\(name)\($0)" }.first { !used.contains($0) && !Self.reserved.contains($0) }
    }

    private static func isInNames(_ letter: Unicode.Scalar) -> Bool { letter.properties.isAlphabetic || letter.properties.generalCategory == .decimalNumber }

    private static let reserved = Set(
        """
        in is as if else for while repeat do let var func return guard switch case default where self super init deinit true false nil try throw throws \
        rethrows catch break continue fallthrough defer import struct class enum extension protocol subscript typealias associatedtype operator \
        precedencegroup static private fileprivate internal public inout some any await
        """.split(separator: " ").map(String.init))

    // MARK: - a rule for the sides picked

    private static let noPlace = Refusal(text: "No place found for it in the code")

    // Names the sides that have none, and writes the rule at the end of the braces they are made in
    func add(_ add: OutlineRequest.Add) throws -> OutlineAnswer.Added {
        guard !add.sides.isEmpty, add.sides.allSatisfy(made.indices.contains) else { throw Self.noPlace }
        let picked = add.sides.compactMap { made[$0] }
        guard picked.count == add.sides.count, let file = picked.first?.file, picked.allSatisfy({ $0.file == file }) else { throw Self.noPlace }
        let source = names.files[file]
        guard !source.tree.hasError else { throw Refusal(text: "\(Self.fileName(source.path)) has a mistake in it, fix that first") }

        var called: [String] = [], changes: [FileEdit.Change] = []
        for (i, side) in zip(add.sides, picked) {
            if let name = side.called {
                called.append(name)
                continue
            }
            guard let name = newName(i, taken: Set(called)) else { throw Self.noPlace }
            called.append(name)
            changes.append(.init(at: start(side.call), old: "", new: "let \(name) = "))
        }
        guard called == add.names, !Parser.parse(source: add.rule).hasError else { throw Refusal(text: "Not added, the code changed in the meantime") }

        let end = try place(for: add.rule, picked, lines[file])
        changes.append(end.change)
        guard let after = FileEdit(file: source.path, text: source.text, changes: changes).applied(to: source.text), !Parser.parse(source: after).hasError
        else { throw Self.noPlace }
        let shift = changes.filter { $0.at < end.change.at }.reduce(0) { $0 + $1.new.utf8.count }
        return added(source, after, shown: Lines(after).place(end.change.at + shift + end.before).line)
    }

    // before: how much of the change is before the rule
    private func place(for rule: String, _ sides: [Made], _ lines: Lines) throws -> (change: FileEdit.Change, before: Int) {
        let around = try sides.map(braces)
        guard let inner = around.indices.max(by: { around[$0].count < around[$1].count }), let block = around[inner].first,
            around.allSatisfy({ own in around[inner].contains { $0.close == own[0].close } })
        else { throw Self.noPlace }
        let close = start(block.close), closing = lines.place(close).line, opening = lines.place(start(block.open)).line
        guard lines.text(closing, upTo: close).contains(where: { !$0.isWhitespace }) else {
            // a line of its own, after the last one that isn't empty
            var line = closing
            while line > opening + 1, lines.isEmpty(line - 1) { line -= 1 }
            // as far in as the statement that makes the side
            let statement = sequence(first: Syntax(sides[inner].call), next: \.parent).first { $0.is(CodeBlockItemSyntax.self) }
            var like = lines.place(statement.map { start($0) } ?? start(sides[inner].call)).line
            if like == opening { like = (opening + 1..<line).last { !lines.isEmpty($0) } ?? closing }
            let indent = String(lines.text(like).prefix { $0 == " " || $0 == "\t" })
            return (.init(at: lines.starts[line], old: "", new: "\(indent)\(rule)\n"), indent.utf8.count)
        }
        // all on one line
        let said = lines.text(closing, upTo: close), space = String(said.reversed().prefix(while: \.isWhitespace).reversed())
        let last = block.close.previousToken(viewMode: .sourceAccurate)?.tokenKind
        let before = last == .semicolon || last == .leftBrace ? " " : "; "
        return (.init(at: close - space.utf8.count, old: space, new: "\(before)\(rule) "), before.utf8.count)
    }

    // the braces around a side that a rule can stand in, from the inside out
    private func braces(_ side: Made) throws -> [(open: TokenSyntax, close: TokenSyntax)] {
        var found: [(open: TokenSyntax, close: TokenSyntax)] = []
        for node in sequence(first: Syntax(side.call), next: \.parent) {
            // at the end of the braces would be in another case
            if node.is(MemberBlockSyntax.self) || node.is(SwitchCaseSyntax.self) { break }
            if let closure = node.as(ClosureExprSyntax.self) { found.append((closure.leftBrace, closure.rightBrace)) }
            if let block = node.as(CodeBlockSyntax.self) { found.append((block.leftBrace, block.rightBrace)) }
            if let block = node.as(AccessorBlockSyntax.self) { found.append((block.leftBrace, block.rightBrace)) }
        }
        guard !found.isEmpty else { throw Self.noPlace }
        return found
    }

    // the lines that differ
    private func added(_ source: SwiftNames.File, _ after: String, shown: Int) -> OutlineAnswer.Added {
        let old = Lines(source.text).all, new = Lines(after).all
        let same = zip(old, new).prefix { $0 == $1 }.count
        let below = min(zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count, min(old.count, new.count) - same)
        return .init(
            file: Self.fileName(source.path), at: same, remove: Array(old[same..<old.count - below]), insert: Array(new[same..<new.count - below]), shown: shown
        )
    }
}

private func start(_ node: some SyntaxProtocol) -> Int { node.positionAfterSkippingLeadingTrivia.utf8Offset }

// a file by its lines, from 0, and its places in UTF-8
private struct Lines {
    private let bytes: [UInt8]
    let starts: [Int]

    init(_ text: String) {
        let bytes = Array(text.utf8)
        self.bytes = bytes
        starts = [0] + bytes.indices.filter { bytes[$0] == 10 }.map { $0 + 1 }
    }

    var all: [String] { starts.indices.map { text($0) } }

    // both from 1
    func offset(line: Int, column: Int) -> Int? {
        guard starts.indices.contains(line - 1), column > 0 else { return nil }
        let at = starts[line - 1] + column - 1
        return at < end(line - 1) ? at : nil
    }

    // the column in UTF-16
    func place(_ at: Int) -> (line: Int, column: Int) {
        let line = (starts.firstIndex { $0 > at } ?? starts.count) - 1
        return (line, text(line, upTo: at).utf16.count)
    }

    func text(_ line: Int, upTo at: Int? = nil) -> String { String(decoding: bytes[starts[line]..<(at ?? end(line))], as: UTF8.self) }

    func isEmpty(_ line: Int) -> Bool { text(line).allSatisfy(\.isWhitespace) }

    private func end(_ line: Int) -> Int { line + 1 < starts.count ? starts[line + 1] - 1 : bytes.count }
}
