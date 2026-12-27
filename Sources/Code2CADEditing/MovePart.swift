import Code2CADCore
import Foundation
import SwiftParser
import SwiftSyntax

// Moves a part: the numbers of the `.offset(…)` on its line in the assembly, or a new one there. A size keeps its name,
// `z: wall` becomes `z: wall + 5`, and what comes to 0 goes. Nothing is written here, the answer is the edits
public func movePart(_ asked: MoveRequest) -> MoveAnswer {
    do { return try Deleting(asked.model).move(by: asked.by) } catch let refusal as Refusal { return MoveAnswer(problem: refusal.text) } catch { return MoveAnswer(problem: "\(error)") }
}

extension Deleting {
    // one solid in the body of an assembly, with what is done to it
    private struct Placed {
        let file: Int
        let item: CodeBlockItemSyntax
        let base: ExprSyntax  // `Cup(radius: 3)` or `cup`
        let steps: [Step]  // in the order they're written
        let type: String?  // the struct that makes it
        let assembly: String
        let inside: [Int]  // the lines of the containers around it
        let repeats: Bool  // in a loop
    }
    private static let axes = ["x", "y", "z"]
    private static let moving: Set<String> = ["offset", "up", "down"]
    private static let roles: Set<String> = ["ghost", "part", "color", "material"]  // these go last

    func move(by: [Double]?) throws -> MoveAnswer {
        if let broken = names.files.first(where: { $0.tree.hasError }) { throw Refusal(text: "\(file(broken.path)) has a mistake in it, fix that first") }
        guard asked.parts.contains(where: { $0.name == asked.part }) else { throw Refusal(text: "Wait until the model is built, then try again") }
        guard case .solid(let shown)? = try root(asked.code.map { ($0.path, $0.text) }) else { throw Refusal(text: "This model is put together by a build function. Move the part in the code") }
        guard assemblies.contains(shown) else { throw Refusal(text: "It's the only part, there is nothing to place it beside") }
        let lines = lines(), mine = try find(asked.part, lines), line = lines[mine]
        try checkUpright(line, lines, shown)

        let run = line.steps.reversed().drop { Self.roles.contains($0.name) }.prefix { Self.moving.contains($0.name) }.reversed()
        var movers = try run.map(Mover.init)
        guard let by else {
            let at = Self.axes.map { axis in movers.last { $0.sizes[axis] != nil }.map { $0.sign * number($0.sizes[axis]!).value } ?? 0 }
            let with = asked.parts.map(\.name).filter { name in name != asked.part && (try? find(name, lines)).map { lines[$0].inside.contains(mine) } == true }
            return MoveAnswer(look: .init(at: at, with: with))
        }
        guard by.count == 3, by.allSatisfy({ $0.isFinite && abs($0) < 1e5 }) else { throw Refusal(text: "That place is too far away") }

        var new: [String: String] = [:]
        for (axis, distance) in zip(Self.axes, by) where abs(distance) >= 0.0005 {
            if let i = movers.lastIndex(where: { $0.sizes[axis] != nil }) { movers[i].move(axis, to: sum(movers[i].sizes[axis]!, distance * movers[i].sign)) }
            else if let i = movers.lastIndex(where: { $0.step.name == "offset" }) { movers[i].move(axis, to: written(distance)) }
            else { new[axis] = written(distance) }
        }
        var changes = try movers.filter(\.isChanged).map { mover -> FileEdit.Change in
            let step = mover.step, from = mover.code.isEmpty ? end(step.access.base!) : start(step.access.declName)
            let old = text(line.file, from..<end(step.call))
            guard !old.contains("//"), !old.contains("/*") else { throw Refusal(text: "There is a comment in its .\(step.name)(…). Move it in the code") }
            return .init(at: from, old: old, new: mover.code)
        }
        if !new.isEmpty {
            let last = line.steps.last { !Self.roles.contains($0.name) }, at = last.map { end($0.call) } ?? end(line.base)
            // on a line of its own where the others are
            let gap = line.steps.map { text(line.file, end($0.access.base!)..<start($0.access.period)) }.first { $0.contains(where: \.isNewline) && $0.allSatisfy(\.isWhitespace) } ?? ""
            changes.append(.init(at: at, old: "", new: "\(gap).\(Mover.offset(new))"))
        }
        guard let first = changes.min(by: { $0.at < $1.at }) else { throw Refusal(text: "It's already there") }

        let source = names.files[line.file], edit = FileEdit(file: source.path, text: source.text, changes: changes)
        guard let done = edit.applied(to: source.text), !Parser.parse(source: done).hasError else { throw Refusal(text: "Its line can't be changed cleanly. Move it in the code") }
        let above = bytes[line.file][..<first.at].count { $0 == 10 } + first.new.utf8.count { $0 == 10 }
        return MoveAnswer(moved: .init(edits: [edit], place: .init(file: file(source.path), line: above + 1)))
    }

    // MARK: - its line

    private func lines() -> [Placed] {
        var found: [Placed] = []
        func read(_ list: CodeBlockItemListSyntax, _ file: Int, _ assembly: String, _ inside: [Int], _ repeats: Bool) {
            for item in list { read(item, Syntax(item.item), file, assembly, inside, repeats) }
        }
        func read(_ item: CodeBlockItemSyntax, _ node: Syntax, _ file: Int, _ assembly: String, _ inside: [Int], _ repeats: Bool) {
            if let statement = node.as(ExpressionStmtSyntax.self) { return read(item, Syntax(statement.expression), file, assembly, inside, repeats) }
            if let loop = node.as(ForStmtSyntax.self) { return read(loop.body.statements, file, assembly, inside, true) }
            if let choice = node.as(IfExprSyntax.self) {
                read(choice.body.statements, file, assembly, inside, repeats)
                switch choice.elseBody {
                case .ifExpr(let next)?: read(item, Syntax(next), file, assembly, inside, repeats)
                case .codeBlock(let block)?: read(block.statements, file, assembly, inside, repeats)
                case nil: break
                }
                return
            }
            guard var expression = node.as(ExprSyntax.self) else { return }
            var steps: [Step] = []
            while let call = expression.as(FunctionCallExprSyntax.self), let access = call.calledExpression.as(MemberAccessExprSyntax.self), let base = access.base {
                steps.insert((access.declName.baseName.text, call, access), at: 0)
                expression = base
            }
            let type = type(of: expression, assembly)
            found.append(Placed(file: file, item: item, base: expression, steps: steps, type: type, assembly: assembly, inside: inside, repeats: repeats))
            if let type, let content = expression.as(FunctionCallExprSyntax.self)?.trailingClosure, takesParts(type) { read(content.statements, file, assembly, inside + [found.count - 1], repeats) }
        }
        for (i, source) in names.files.enumerated() {
            for item in source.tree.statements {
                guard let members = item.item.as(StructDeclSyntax.self)?.memberBlock ?? item.item.as(ExtensionDeclSyntax.self)?.memberBlock,
                      let assembly = SwiftNames.typeName(Syntax(item.item)), assemblies.contains(assembly) else { continue }
                for binding in members.members.compactMap({ $0.decl.as(VariableDeclSyntax.self) }).flatMap(\.bindings) where binding.pattern.trimmedDescription == "body" {
                    if case .getter(let list)? = binding.accessorBlock?.accessors { read(list, i, assembly, [], false) }
                }
            }
        }
        return found
    }

    // `Cup(…)`, or a property or a constant that holds one
    private func type(of base: ExprSyntax, _ assembly: String) -> String? {
        if let called = base.as(FunctionCallExprSyntax.self)?.calledExpression.as(DeclReferenceExprSyntax.self) { return SwiftNames.plain(called.baseName) }
        guard let name = base.as(DeclReferenceExprSyntax.self)?.baseName else { return nil }
        var around: Set<SyntaxIdentifier> = [], node = Syntax(base).parent
        while let at = node { around.insert(at.id); node = at.parent }
        let declared = names.declarations(of: SwiftNames.plain(name))
        let near = declared.last { if case .node(let id) = $0.scope { around.contains(id) } else { false } } ?? declared.first { $0.scope == .type(assembly) }
        guard let binding = near?.token.parent?.parent?.as(PatternBindingSyntax.self) else { return nil }
        if let type = binding.typeAnnotation?.type.as(IdentifierTypeSyntax.self) { return SwiftNames.plain(type.name) }
        var value = binding.initializer?.value
        while let call = value?.as(FunctionCallExprSyntax.self) {
            if let called = call.calledExpression.as(DeclReferenceExprSyntax.self) { return SwiftNames.plain(called.baseName) }
            value = call.calledExpression.as(MemberAccessExprSyntax.self)?.base
        }
        return nil
    }

    // the name in its last `.part("…")` or `.ghost("…")`: "" when it isn't a plain text, nil without one
    private func givenName(_ line: Placed) -> String? {
        guard let argument = line.steps.last(where: { ["part", "ghost"].contains($0.name) })?.call.arguments.first, argument.label == nil else { return nil }
        guard let segments = argument.expression.as(StringLiteralExprSyntax.self)?.segments, segments.count == 1, case .stringSegment(let text)? = segments.first else { return "" }
        return text.content.text
    }

    private func find(_ part: String, _ lines: [Placed]) throws -> Int {
        let given = lines.map(givenName), called = given.indices.filter { given[$0] == part }
        if called.count == 1 {
            guard !lines[called[0]].repeats else { throw Refusal(text: "A loop in \(lines[called[0]].assembly) places it. Move it in the code") }
            return called[0]
        }
        let unclear = Refusal(text: "Studio can't tell which line of the assembly places it. Move it in the code")
        guard called.isEmpty, let type = asked.parts.first(where: { $0.name == part })?.owner, !type.isEmpty else { throw unclear }
        var mine = lines.indices.filter { lines[$0].type == type && given[$0] == nil }
        guard !mine.isEmpty else { throw Refusal(text: given.contains("") ? "A loop places it, or its name is worked out. Move it in the code" : "\(type) has no line of its own in the assembly. Move it in the code") }
        guard !mine.contains(where: { lines[$0].repeats }) else { throw Refusal(text: "A loop in \(lines[mine[0]].assembly) places it. Move it in the code") }
        guard !mine.contains(where: { i in lines[i].steps.contains { ["at", "repeated"].contains($0.name) } && asked.printed.contains(part) }) else { throw Refusal(text: "A pattern places it with its copies. Move them in the code") }
        // letCAD counts them in the order they're written, cube, cube-2, after one that is only shown
        let base = partName(ofType: type)
        func turn(_ name: String) -> Int? { name == base ? 1 : name.hasPrefix(base + "-") ? Int(name.dropFirst(base.count + 1)) : nil }
        var left = asked.parts.filter { $0.owner == type && !given.contains($0.name) }.compactMap { turn($0.name) }.sorted()
        guard left.count == mine.count, Set(left).count == left.count, Set(mine.map { lines[$0].assembly }).count == 1, let place = turn(part) else { throw unclear }
        let ghosts = mine.filter { i in lines[i].steps.contains { $0.name == "ghost" } }
        guard ghosts.count < 2 else { throw unclear }
        if let ghost = ghosts.first {
            if place == 1 { return ghost }
            mine.removeAll { $0 == ghost }
            left.removeAll { $0 == 1 }
        }
        guard let i = left.firstIndex(of: place), i < mine.count else { throw unclear }
        return mine[i]
    }

    // x, y and z on its line are those of the model: nothing around it is turned, or there more than once
    private func checkUpright(_ line: Placed, _ lines: [Placed], _ shown: String) throws {
        func check(_ around: Placed, _ type: String) throws {
            guard !around.repeats, around.steps.allSatisfy({ Self.moving.contains($0.name) || Self.roles.contains($0.name) || $0.name == "once" }) else {
                throw Refusal(text: "It's in \(type), which is turned or repeated. Move it in the code")
            }
        }
        for i in line.inside {
            guard let type = lines[i].type else { continue }
            try check(lines[i], type)
            guard !turnsContent(type) else { throw Refusal(text: "\(type) turns or repeats what is in it. Move it in the code") }
        }
        guard line.assembly != shown else { return }
        let uses = lines.filter { $0.type == line.assembly }
        guard uses.count == 1 else { throw Refusal(text: "\(line.assembly) is in the model more than once, so more parts would move. Move it in the code") }
        try check(uses[0], line.assembly)
        try checkUpright(uses[0], lines, shown)
    }

    private func turnsContent(_ type: String) -> Bool {
        names.files.flatMap { $0.tree.statements }.compactMap { $0.item.as(StructDeclSyntax.self) }.filter { SwiftNames.plain($0.name) == type }.contains { own in
            let held = own.memberBlock.members.compactMap { $0.decl.as(VariableDeclSyntax.self) }.filter { $0.attributes.trimmedDescription.contains("Builder") }
                .flatMap(\.bindings).map(\.pattern.trimmedDescription)
            return own.tokens(viewMode: .sourceAccurate).contains { token in
                guard held.contains(token.text), token.parent?.is(DeclReferenceExprSyntax.self) == true else { return false }
                var node = token.parent!
                while let access = node.parent?.as(MemberAccessExprSyntax.self), access.base?.id == node.id, let call = access.parent?.as(FunctionCallExprSyntax.self) {
                    guard Self.moving.contains(access.declName.baseName.text) else { return true }
                    node = Syntax(call)
                }
                return false
            }
        }
    }

    // MARK: - its numbers

    // `.offset(x: 2)`, `.up(2)` or `.down(2)`
    private struct Mover {
        let step: Step
        var sizes: [String: ExprSyntax] = [:]
        private var texts: [String: String] = [:]
        private(set) var isChanged = false
        var sign: Double { step.name == "down" ? -1 : 1 }

        init(_ step: Step) throws {
            self.step = step
            for argument in step.call.arguments {
                let axis = step.name == "offset" ? argument.label?.text ?? "" : "z"
                guard Deleting.axes.contains(axis) else { throw Refusal(text: "Studio can't read its .\(step.name)(…). Move it in the code") }
                (sizes[axis], texts[axis]) = (argument.expression, argument.expression.trimmedDescription)
            }
        }

        mutating func move(_ axis: String, to text: String?) {
            texts[axis] = text
            isChanged = true
        }

        // empty when it no longer moves anything
        var code: String {
            if step.name == "offset" { return texts.isEmpty ? "" : Self.offset(texts) }
            guard let z = texts["z"] else { return "" }
            guard z.hasPrefix("-"), Double(z) != nil else { return "\(step.name)(\(z))" }
            return "\(step.name == "up" ? "down" : "up")(\(z.dropFirst()))"
        }

        static func offset(_ texts: [String: String]) -> String { "offset(\(Deleting.axes.compactMap { axis in texts[axis].map { "\(axis): \($0)" } }.joined(separator: ", ")))" }
    }

    private func literal(_ expression: ExprSyntax) -> Double? {
        if let minus = expression.as(PrefixOperatorExprSyntax.self), minus.operator.text == "-" { return literal(minus.expression).map { -$0 } }
        guard expression.is(IntegerLiteralExprSyntax.self) || expression.is(FloatLiteralExprSyntax.self) else { return nil }
        return Double(expression.trimmedDescription.replacingOccurrences(of: "_", with: ""))
    }

    // the number a size ends with, 5 for `wall + 5`, and what is before it: nothing for `5`
    private func number(_ size: ExprSyntax) -> (value: Double, before: String?) {
        if let value = literal(size) { return (value, nil) }
        let all = size.trimmedDescription
        guard let parts = size.as(SequenceExprSyntax.self)?.elements.map({ $0 }) else { return (0, all) }
        let signs = parts.compactMap { $0.as(BinaryOperatorExprSyntax.self)?.operator.text }
        // `isTall ? 5 : 3`
        guard signs.count == parts.count / 2, signs.allSatisfy({ ["+", "-", "*", "/", "%"].contains($0) }) else { return (0, "(\(all))") }
        guard let last = parts.last, let value = literal(last), ["+", "-"].contains(signs.last) else { return (0, all) }
        let before = parts.dropLast(2).map(\.description).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        return (signs.last == "-" ? -value : value, before)
    }

    // nil for nothing
    private func sum(_ size: ExprSyntax, _ distance: Double) -> String? {
        let (value, before) = number(size)
        let new = ((value + distance) * 1000).rounded() / 1000
        guard let before else { return new == 0 ? nil : written(new) }
        return new == 0 ? before : "\(before) \(new < 0 ? "-" : "+") \(written(abs(new)))"
    }

    private func written(_ value: Double) -> String {
        let v = (value * 1000).rounded() / 1000
        return v == v.rounded() ? "\(Int(v))" : "\(v)"
    }
}
