import StudioCore
import Foundation
import SwiftParser
import SwiftSyntax

// Another one of a part: a second line in the assembly, beside it or mirrored, or a pattern at the end of its own line,
// `Post().at(Pattern.corners(50, 30))`. A model that is one solid gets an assembly. Nothing is written here, the answer is the edits
public func copyPart(_ asked: CopyRequest) -> CopyAnswer {
    do { return try Deleting(asked.model).copy(asked) } catch let refusal as Refusal { return CopyAnswer(problem: refusal.text) } catch { return CopyAnswer(problem: "\(error)") }
}

extension Deleting {
    struct Line {
        let file: Int
        let item: CodeBlockItemSyntax
    }
    typealias Step = (name: String, call: FunctionCallExprSyntax, access: MemberAccessExprSyntax)
    // these say what a part is, not where
    private static let dressing: Set<String> = ["ghost", "part", "color"]
    private static let copying: Set<String> = ["at", "repeated"]

    func copy(_ request: CopyRequest) throws -> CopyAnswer {
        if let broken = names.files.first(where: { $0.tree.hasError }) { throw Refusal(text: "\(file(broken.path)) has a mistake in it, fix that first") }
        guard let part = asked.parts.first(where: { $0.name == asked.part }) else { throw Refusal(text: "Wait until the model is built, then try again") }
        guard case .solid(let shown)? = try root(asked.code.map { ($0.path, $0.text) }) else { throw Refusal(text: "This model is put together by a build function. Change it in the code") }
        if part.owner == shown, !assemblies.contains(shown) { return try alone(request, shown) }

        let (line, others) = try line(of: part, in: shown)
        let steps = steps(line.item), ghost = steps.first { $0.name == "ghost" }
        let isRepeated = steps.contains { Self.copying.contains($0.name) }
        if let type = part.owner, takesParts(type) { throw Refusal(text: "\(type) holds other parts. Copy it in the code") }
        // the solids of a reference are one part, the others are a part each
        if isRepeated, ghost == nil { throw Refusal(text: "It's repeated already. Change its pattern in the code") }
        switch request.way {
        case .duplicate(let by):
            guard by.isFinite, abs(by) < 1e6 else { throw Refusal(text: "Wait until the model is built, then try again") }
            return try second(line, others, moved(line, steps, by: by), part.name, request)
        case .mirror(let axis):
            return try second(line, others, [insertion(".mirrored(.\(axis.rawValue))", before: Self.dressing, line, steps)], part.name, request)
        case .look, .corners, .row, .around:
            if isRepeated { throw Refusal(text: "It's repeated already. Change its pattern in the code") }
            if steps.contains(where: { $0.name == "part" }) { throw Refusal(text: "Its .part(…) would give all of them the same name. Repeat it in the code") }
            let place = steps.first { !Self.dressing.contains($0.name) && $0.name != "up" && $0.name != "down" }.flatMap { $0.name == "offset" ? $0 : nil }
            if request.way == .look { return CopyAnswer(look: .init(width: place.flatMap { doubled($0, "x") }, depth: place.flatMap { doubled($0, "y") })) }
            var changes = [insertion(try pattern(request.way), before: ghost == nil ? [] : Self.dressing, line, steps)]
            if case .corners = request.way, let place { changes += without(["x", "y"], place, line) }
            return try answer([line.file: changes], part.name, at: changes[0], in: line.file, request, usesParts: usesParts(request.way))
        }
    }

    // MARK: - its line

    // the one of these lines that makes this part
    func line(of part: RenameRequest.Part, in shown: String) throws -> (Line, all: [Line]) {
        let (own, lines) = try ownLines(of: part)
        guard own.count == 1, let found = own.first else { throw several(part) }
        // directly in the assembly that is shown
        var up = found.item.parent
        while let at = up, !at.is(AccessorBlockSyntax.self) {
            if at.is(ClosureExprSyntax.self) { throw Refusal(text: "It's inside \(at.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.trimmedDescription ?? "another part"), so it can't be copied on its own") }
            if at.is(ForStmtSyntax.self) { throw Refusal(text: "It's made in a loop. Change that in the code") }
            up = at.parent
        }
        while let at = up, !at.is(MemberBlockSyntax.self) { up = at.parent }
        if let owner = SwiftNames.typeName(up?.parent), owner != shown { throw Refusal(text: "It's inside \(owner), so it can't be copied on its own") }
        return (found, lines)
    }

    // the lines that make this part, of all those of its struct. A pattern is one line, for all its copies; references without
    // a name of their own are one part. The names are given as letCAD does it: the second Post is "post-2"
    func ownLines(of part: RenameRequest.Part) throws -> (own: [Line], all: [Line]) {
        guard let type = part.owner, !type.isEmpty else { throw Refusal(text: "Studio can't tell which code makes this part. Change it in the code") }
        let lines = lines(of: type), base = partName(ofType: type)
        guard !lines.isEmpty else { throw Refusal(text: "\(type) has no line of its own in the assembly. Change it in the code") }
        let known = Set(asked.parts.filter { $0.owner == type }.map(\.name))
        guard lines.count > 1, known.count > 1 else { return (lines, lines) }
        let given = lines.map { name($0, base) }
        var taken = Set(given.compactMap { $0 }), all: [String] = []
        for name in given {
            var free = name ?? base, n = 1
            while name == nil, !taken.insert(free).inserted { n += 1; free = "\(base)-\(n)" }
            all.append(free)
        }
        // else one makes several, or none, or it isn't known which assembly comes first
        guard Set(all) == known, Set(lines.map { body($0.item) }).count == 1 else { throw several(part) }
        return (zip(lines, all).filter { $1 == part.name }.map(\.0), lines)
    }

    // the assembly's that a line is in
    private func body(_ item: CodeBlockItemSyntax) -> SyntaxIdentifier? {
        var up = item.parent
        while let at = up, !at.is(AccessorBlockSyntax.self) { up = at.parent }
        return up?.id
    }

    private func several(_ part: RenameRequest.Part) -> Refusal { Refusal(text: "\(part.owner ?? "") is used in several places. Change the one you mean in the code") }

    // every line of an assembly that is only this type, also by a property that holds it, in the order they are written
    func lines(of type: String) -> [Line] {
        var found: [Line] = [], seen: Set<SyntaxIdentifier> = []
        let isOwn = names.declarations(of: type).contains(where: \.isType)
        for (i, token) in isOwn ? names.references(toGlobalType: type) : names.places(of: type) where ownCode(Syntax(token)) == nil {
            if let item = line(token.parent, called: true) {
                found.append(Line(file: i, item: item))
            } else if let holder = holder(of: Syntax(token), type), seen.insert(holder.item.id).inserted, let name = names.declarations(of: SwiftNames.plain(holder.name)).first(where: { $0.token == holder.name }) {
                found += names.references(to: name).compactMap { use in line(use.node, called: false).map { Line(file: use.file, item: $0) } }
            }
        }
        return found.sorted { ($0.file, start($0.item)) < ($1.file, start($1.item)) }
    }

    // the name given on the line; nil where it's named after its struct
    private func name(_ line: Line, _ base: String) -> String? {
        guard let step = steps(line.item).first(where: { ["part", "ghost"].contains($0.name) }) else { return nil }
        return step.call.arguments.first { $0.label == nil }.map { $0.expression.as(StringLiteralExprSyntax.self)?.representedLiteralValue ?? "" } ?? base
    }

    // MARK: - a second line

    private func second(_ line: Line, _ others: [Line], _ changes: [FileEdit.Change], _ name: String, _ request: CopyRequest) throws -> CopyAnswer {
        let i = line.file, steps = steps(line.item), from = start(line.item), to = end(line.item.item)
        let base = name.replacing(/[- ][0-9]+$/, with: ""), space = base.contains(" ") ? " " : "-"
        let free = (2...).lazy.map { "\(base)\(space)\($0)" }.first { name in !asked.parts.contains { $0.name == name } }!
        var changes = changes
        // a name written on the line, or that of its struct, stays as it is when there are two
        if let named = steps.first(where: { ["part", "ghost"].contains($0.name) }) {
            if let given = named.call.arguments.first(where: { $0.label == nil })?.expression {
                guard given.as(StringLiteralExprSyntax.self)?.representedLiteralValue != nil else { throw Refusal(text: "Its name is worked out in the code. Copy it there") }
                changes.append(replacing(range(given), "\"\(free)\"", i))
            } else if let open = named.call.leftParen {
                changes.append(.init(at: end(open), old: "", new: "\"\(free)\"" + (named.call.arguments.isEmpty ? "" : ", ")))
            }
        }
        guard let copy = FileEdit(file: "", text: text(i, from..<to), changes: changes.map { .init(at: $0.at - from, old: $0.old, new: $0.new) }).applied(to: text(i, from..<to)) else { throw Refusal(text: "Its line can't be copied cleanly. Copy it in the code") }

        // after the last one like it, so those that are there keep their names; right after its own line when they are written
        let isNamed = steps.contains { ["part", "ghost"].contains($0.name) }
        let after = isNamed ? line : others.last { $0.file == i && $0.item.parent?.id == line.item.parent?.id } ?? line
        let finish = end(after.item.item), end = bytes[i][finish...].firstIndex(of: 10).map { $0 > finish && bytes[i][$0 - 1] == 13 ? $0 - 1 : $0 } ?? bytes[i].count
        let rest = text(i, finish..<end).trimmingCharacters(in: .whitespaces), lineStart = bytes[i][..<start(after.item)].lastIndex(of: 10).map { $0 + 1 } ?? 0
        let indent = text(i, lineStart..<start(after.item))
        let isAlone = indent.allSatisfy(\.isWhitespace) && (rest.isEmpty || rest.hasPrefix("//"))
        let added = isAlone ? FileEdit.Change(at: end, old: "", new: (names.files[i].text.contains("\r\n") ? "\r\n" : "\n") + indent + copy) : .init(at: finish, old: "", new: "; \(copy)")
        return try answer([i: [added]], free, at: added, in: i, request, usesParts: false)
    }

    // `.offset(x: 5, z: 2)` becomes `.offset(x: 35, z: 2)`
    private func moved(_ line: Line, _ steps: [Step], by: Double) -> [FileEdit.Change] {
        guard let last = steps.first(where: { !Self.dressing.contains($0.name) }), last.name == "offset", let open = last.call.leftParen else {
            return [insertion(".offset(x: \(number(by)))", before: Self.dressing, line, steps)]
        }
        guard let x = last.call.arguments.first(where: { $0.label?.text == "x" })?.expression else {
            return [.init(at: end(open), old: "", new: "x: \(number(by))" + (last.call.arguments.isEmpty ? "" : ", "))]
        }
        return [replacing(range(x), adding(by, to: x), line.file)]
    }

    // MARK: - a pattern

    private func usesParts(_ way: CopyRequest.Way) -> Bool {
        switch way {
        case .corners, .row: true
        default: false
        }
    }

    private func pattern(_ way: CopyRequest.Way) throws -> String {
        switch way {
        case .corners(let width, let depth): ".at(Pattern.corners(\(try size(width)), \(try size(depth))))"
        case .row(let count, let spacing, let axis): ".at(Pattern.row(\(try self.count(count)), spacing: \(try size(spacing))\(axis == .y ? ", along: .y" : "")))"
        case .around(let count): ".repeated(\(try self.count(count)))"
        case .look, .duplicate, .mirror: ""
        }
    }

    // a number or a formula of the model's own sizes, as typed
    private func expression(_ typed: String) throws -> ExprSyntax {
        let text = typed.trimmingCharacters(in: .whitespaces), tree = Parser.parse(source: text)
        guard !tree.hasError, tree.statements.count == 1, let expression = tree.statements.first?.item.as(ExprSyntax.self), terms(expression) != nil,
              expression.trimmedDescription == text, !text.contains(where: \.isNewline) else { throw Refusal(text: text.isEmpty ? "Give a size" : "“\(text)” isn't a size") }
        if let unknown = expression.tokens(viewMode: .sourceAccurate).first(where: { $0.parent?.is(DeclReferenceExprSyntax.self) == true && $0.parent?.parent?.as(MemberAccessExprSyntax.self)?.declName.id != $0.parent?.id && !names.uses(SwiftNames.plain($0)) }) {
            throw Refusal(text: "There is no size called \(unknown.text)")
        }
        return expression
    }
    private func size(_ typed: String) throws -> String {
        let size = try expression(typed)
        guard value(size).map({ $0 > 0 && $0 < 10_000 }) ?? true else { throw Refusal(text: "The sizes have to be above 0 mm") }
        return size.trimmedDescription
    }
    private func count(_ typed: String) throws -> String {
        let count = try expression(typed)
        guard value(count).map({ $0 == $0.rounded() && (2...200).contains($0) }) ?? true else { throw Refusal(text: "The count has to be a whole number from 2 to 200") }
        return count.trimmedDescription
    }

    // the calls at the end of a line go where the others are, on a line of their own or not
    private func insertion(_ new: String, before: Set<String>, _ line: Line, _ steps: [Step]) -> FileEdit.Change {
        let after = steps.prefix { before.contains($0.name) }.last
        let beside = steps.dropFirst(steps.prefix { before.contains($0.name) }.count).first ?? steps.last
        var space = ""
        if let access = beside?.access, let base = access.base {
            let gap = text(line.file, end(base)..<start(access.period))
            if gap.allSatisfy(\.isWhitespace) { space = gap }
        }
        return .init(at: after?.access.base.map { end($0) } ?? end(line.item.item), old: "", new: space + new)
    }

    // `.offset(x: 5, y: 3, z: 2)` without x and y, and all of it when nothing is left
    private func without(_ labels: Set<String>, _ step: Step, _ line: Line) -> [FileEdit.Change] {
        let left = step.call.arguments.filter { !labels.contains($0.label?.text ?? "") }
        guard left.count < step.call.arguments.count, let base = step.access.base, let open = step.call.leftParen, let close = step.call.rightParen else { return [] }
        if left.isEmpty { return [replacing(end(base)..<end(step.call), "", line.file)] }
        return [replacing(end(open)..<start(close), left.map { "\($0.label.map { "\($0.text): " } ?? "")\($0.expression.trimmedDescription)" }.joined(separator: ", "), line.file)]
    }

    // MARK: - formulas

    private func number(_ value: Double) -> String {
        let v = (value * 1000).rounded() / 1000
        return v == v.rounded() ? "\(Int(v))" : "\(v)"
    }

    private func value(_ expression: ExprSyntax) -> Double? {
        if let minus = expression.as(PrefixOperatorExprSyntax.self), minus.operator.text == "-" { return value(minus.expression).map(-) }
        guard expression.is(IntegerLiteralExprSyntax.self) || expression.is(FloatLiteralExprSyntax.self) else { return nil }
        return Double(expression.trimmedDescription.replacing("_", with: ""))
    }

    // `width / 2 - 8` and 20 is `width / 2 + 12`
    private func adding(_ by: Double, to x: ExprSyntax) -> String {
        if let value = value(x) { return number(value + by) }
        var by = by, old = terms(x) == nil ? "(\(x.trimmedDescription))" : x.trimmedDescription
        if let last = terms(x)?.last, last.parts.count == 1, let value = value(last.parts[0]), let elements = x.as(SequenceExprSyntax.self)?.elements {
            by += last.minus ? -value : value
            old = elements.dropLast(2).map(\.description).joined().trimmingCharacters(in: .whitespaces)
        }
        return number(by) == "0" ? old : "\(old) \(by < 0 ? "-" : "+") \(number(abs(by)))"
    }

    // what is added up in it, each as its factors with the * and / between them; nil when it's more than that
    private func terms(_ expression: ExprSyntax) -> [(minus: Bool, parts: [ExprSyntax])]? {
        var terms: [(minus: Bool, parts: [ExprSyntax])] = [(false, [])]
        for (n, each) in (expression.as(SequenceExprSyntax.self).map { Array($0.elements) } ?? [expression]).enumerated() {
            if n % 2 == 0 {
                guard value(each) != nil || each.is(DeclReferenceExprSyntax.self) || each.is(MemberAccessExprSyntax.self) || each.is(TupleExprSyntax.self)
                    || each.is(FunctionCallExprSyntax.self) || each.as(PrefixOperatorExprSyntax.self)?.operator.text == "-" else { return nil }
                terms[terms.count - 1].parts.append(each)
            } else {
                guard let sign = each.as(BinaryOperatorExprSyntax.self)?.operator.text else { return nil }
                switch sign {
                case "+", "-": terms.append((sign == "-", []))
                case "*", "/": terms[terms.count - 1].parts.append(each)
                default: return nil
                }
            }
        }
        return terms
    }

    // from the middle to a corner is half of what is between two: `width / 2 - 5` gives `width - 10`. Without a sign in front,
    // as it's the same four corners. nil in the middle
    private func doubled(_ step: Step, _ label: String) -> String? {
        guard let x = step.call.arguments.first(where: { $0.label?.text == label })?.expression else { return nil }
        if let value = value(x) { return value == 0 ? nil : number(abs(value) * 2) }
        guard var terms = terms(x) else { return "2 * (\(x.trimmedDescription))" }
        if let minus = terms[0].parts[0].as(PrefixOperatorExprSyntax.self) {
            terms[0].parts[0] = minus.expression
            for n in terms.indices.dropFirst() { terms[n].minus.toggle() }
        }
        let twice = terms.map { term in
            var parts = term.parts.map(\.trimmedDescription)
            if let first = value(term.parts[0]) {
                parts[0] = number(first * 2)
            } else if parts.count > 2, parts[parts.count - 2] == "/", let by = value(term.parts.last!), by != 0 {
                parts.removeLast(by == 2 ? 2 : 1)
                if by != 2 { parts.append(number(by / 2)) }
            } else { parts = ["2", "*"] + parts }
            if terms.count == 1, parts.count == 1, let inner = term.parts[0].as(TupleExprSyntax.self), inner.elements.count == 1 { return inner.elements.trimmedDescription }
            return parts.joined(separator: " ")
        }
        return zip(terms, twice).enumerated().map { n, each in (n == 0 ? "" : each.0.minus ? " - " : " + ") + each.1 }.joined()
    }

    // MARK: - the answer

    private func replacing(_ range: Range<Int>, _ new: String, _ i: Int) -> FileEdit.Change { .init(at: range.lowerBound, old: text(i, range), new: new) }

    private func answer(_ changes: [Int: [FileEdit.Change]], _ part: String, at: FileEdit.Change, in i: Int, _ request: CopyRequest, usesParts: Bool) throws -> CopyAnswer {
        func lines(_ text: String) -> Int { text.utf8.count { $0 == 10 } }
        // what is taken away before it may be a line too
        let line = 1 + bytes[i][..<at.at].count { $0 == 10 } + (changes[i] ?? []).filter { $0.at < at.at }.reduce(0) { $0 + lines($1.new) - lines($1.old) } + (at.new.first?.isNewline == true ? 1 : 0)
        var changes = changes, edits: [FileEdit] = []
        if usesParts {
            if let brings = HoleEdit.importingParts(names.files[i].text) { changes[i, default: []].append(brings) }
            edits += try linked(request)
        }
        edits = changes.sorted { $0.key < $1.key }.map { FileEdit(file: names.files[$0.key].path, text: names.files[$0.key].text, changes: $0.value) } + edits
        try check(edits, try root(asked.code.map { ($0.path, $0.text) }))
        return CopyAnswer(made: .init(edits: edits, part: part, place: .init(file: file(names.files[i].path), line: line)))
    }

    private func linked(_ request: CopyRequest) throws -> [FileEdit] {
        if request.hasParts { return [] }
        guard let package = request.package, let edit = HoleEdit.linkingParts((package.path, package.text)) else { throw Refusal(text: "The model needs letCAD's Parts for a pattern. Add it in Package.swift first") }
        return [edit]
    }

    private func check(_ edits: [FileEdit], _ shows: ModelRoot?) throws {
        var code = Dictionary(asked.code.map { ($0.path, $0.text) }, uniquingKeysWith: { a, _ in a })
        for edit in edits where edit.file.hasSuffix(".swift") && (edit.before.isEmpty || code[edit.file] != nil) {
            guard let text = edit.applied(to: code[edit.file] ?? ""), !Parser.parse(source: text).hasError else { throw Refusal(text: "Its line can't be changed cleanly. Change it in the code") }
            code[edit.file] = text
        }
        guard try root(code.map { ($0.key, $0.value) }) == shows else { throw Refusal(text: "Studio would show another model. Change it in the code") }
    }

    // MARK: - a model that is one solid

    private func alone(_ request: CopyRequest, _ solid: String) throws -> CopyAnswer {
        let lines: [String], part = asked.part
        switch request.way {
        case .look: return CopyAnswer(look: .init())
        case .duplicate(let by):
            guard by.isFinite, abs(by) < 1e6 else { throw Refusal(text: "Wait until the model is built, then try again") }
            lines = ["\(solid)()", "\(solid)().offset(x: \(number(by)))"]
        case .mirror(let axis): lines = ["\(solid)()", "\(solid)().mirrored(.\(axis.rawValue))"]
        case .corners, .row, .around: lines = ["\(solid)()\(try pattern(request.way))"]
        }
        let model = AddRequest(shape: nil, name: nil, right: 0, module: asked.module, parts: asked.parts.map(\.name), code: asked.code, config: asked.config, taken: request.taken)
        let made = try assemble(lines, of: solid, named: "\(solid)s", imports: usesParts(request.way) ? "Parts" : "LetCAD", model)
        let edits = made.edits + (usesParts(request.way) ? try linked(request) : [])
        return CopyAnswer(made: .init(edits: edits, part: lines.count > 1 ? "\(partName(ofType: solid))-2" : part, place: .init(file: file(made.edits[0].file), line: 5 + lines.count - 1)))
    }
}
