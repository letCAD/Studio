import StudioCore
import Foundation
import SwiftParser
import SwiftSyntax

// Takes a part out of a model: its lines in the assemblies, the struct that makes it with its file, and what goes by its
// name in code2cad.json, simulation.json and the marks in comments. When other code still needs it nothing is deleted, and
// the answer says where. Nothing is written here, the answer is the edits
public func deletePart(_ asked: DeleteRequest) -> DeleteAnswer {
    do { return DeleteAnswer(deleted: try Deleting(asked).answer()) } catch let used as StillUsed { return DeleteAnswer(problem: used.text, place: used.place) } catch let refusal as Refusal { return DeleteAnswer(problem: refusal.text) } catch { return DeleteAnswer(problem: "\(error)") }
}

struct StillUsed: Error {
    let text: String
    let place: DeleteAnswer.Place
}

struct Deleting {
    let asked: DeleteRequest
    let names: SwiftNames
    let bytes: [[UInt8]]
    let assemblies: Set<String>  // the structs that are one
    // where a container's content stays: these are for all that is in it
    private static let placing: Set<String> = ["offset", "rotated", "mirrored", "at"]

    init(_ asked: DeleteRequest) {
        self.asked = asked
        names = SwiftNames(asked.code.map { ($0.path, $0.text) }, module: asked.module)
        bytes = asked.code.map { Array($0.text.utf8) }
        assemblies = Set(names.files.flatMap { $0.tree.statements }.compactMap { item in
            let kinds = item.item.as(StructDeclSyntax.self)?.inheritanceClause ?? item.item.as(ExtensionDeclSyntax.self)?.inheritanceClause
            let isOne = kinds?.inheritedTypes.contains { $0.type.trimmedDescription.split { !($0.isLetter || $0.isNumber) }.contains("Assembly") } == true
            return isOne ? SwiftNames.typeName(Syntax(item.item)) : nil
        })
    }

    struct Cut {
        var range: Range<Int>
        var new = ""
    }

    func answer() throws -> DeleteAnswer.Deleted {
        if let broken = names.files.first(where: { $0.tree.hasError }) { throw Refusal(text: "\(file(broken.path)) has a mistake in it, fix that first") }
        guard let part = asked.parts.first(where: { $0.name == asked.part }) else { throw Refusal(text: "Wait until the model is built, then try again") }
        guard let root = try root(asked.code.map { ($0.path, $0.text) }) else { throw Refusal(text: "There is no model to delete it from") }
        guard case .solid(let shown) = root else { throw Refusal(text: "This model is put together by a build function. Delete the part in the code") }
        guard let type = part.owner, !type.isEmpty else { throw Refusal(text: "Studio can't tell which code makes this part. Delete it in the code") }
        let gone = Set(asked.parts.filter { $0.owner == type }.map(\.name))
        // one of several, on a line of its own: the others stay, with the struct
        if gone.count > 1, lines(of: type).count > 1 {
            guard asked.printed.contains(where: { $0 != part.name }) else { throw Refusal(text: "It's the only part, so there would be no model left") }
            return try one(ownLines(of: part).own, type, part.name)
        }
        guard type != shown, !asked.printed.allSatisfy(gone.contains) else { throw Refusal(text: "It's the only part, so there would be no model left") }
        let declared = names.declarations(of: type).filter(\.isType)
        guard !declared.isEmpty else { throw Refusal(text: "\(type) isn't a struct of this model. Delete its line in the assembly") }
        guard declared.count == 1, declared[0].scope == .everywhere else { throw Refusal(text: "\(type) is inside another type or written more than once. Delete it in the code") }
        let base = Set(gone.map { $0.replacing(/-[0-9]+$/, with: "") })
        guard base.count == 1 else { throw Refusal(text: "\(type) makes several parts: \(gone.sorted().joined(separator: ", ")). Delete the one you mean in the code") }

        var cuts = [[Cut]](repeating: [], count: names.files.count), lines: [(file: Int, item: CodeBlockItemSyntax, call: FunctionCallExprSyntax?)] = []
        let uses = names.references(toGlobalType: type).map { (file: $0.file, node: Syntax($0.token)) }
        // the struct and its extensions, and what is in them
        var others: [(file: Int, node: Syntax)] = []
        for use in uses {
            if let whole = ownCode(use.node) { if !cuts[use.file].contains(where: { $0.range == range(whole) }) { cuts[use.file].append(Cut(range: range(whole))) } } else { others.append(use) }
        }
        others.removeAll { inside(cuts[$0.file], $0.node) }
        // what holds it: `var cup = Cup()`
        var holders: [(file: Int, declared: SwiftNames.Declared, item: Syntax)] = []
        for use in others {
            if let item = line(use.node.parent, called: true) { lines.append((use.file, item, call(of: use.node))); continue }
            guard let holder = holder(of: use.node, type) else { throw used(use.file, use.node, type) }
            guard holder.holds == nil else { throw used(use.file, use.node, type, "\(type) holds other parts") }
            if holders.contains(where: { $0.item == holder.item }) { continue }
            guard let name = names.declarations(of: SwiftNames.plain(holder.name)).first(where: { $0.token == holder.name }) else { throw used(use.file, use.node, type) }
            holders.append((use.file, name, holder.item))
        }
        for holder in holders {
            for use in names.references(to: holder.declared) where !inside(cuts[use.file], use.node) && !holders.contains(where: { $0.file == use.file && range($0.item).contains(start(use.node)) }) {
                guard let item = line(use.node, called: false) else { throw used(use.file, use.node, SwiftNames.plain(holder.declared.token)) }
                lines.append((use.file, item, nil))
            }
            cuts[holder.file].append(Cut(range: range(holder.item)))
        }
        try checkNotEmpty(lines.map(\.item))
        for (file, item, call) in lines { cuts[file].append(try content(of: call, type, in: item, file).map { Cut(range: range(item), new: $0) } ?? Cut(range: range(item))) }

        // the file, when nothing else is in it
        var files: Set<Int> = []
        for i in names.files.indices {
            let left = names.files[i].tree.statements.filter { item in !cuts[i].contains { $0.new.isEmpty && $0.range.lowerBound <= start(item) && $0.range.upperBound >= end(item) } }
            if left.count < names.files[i].tree.statements.count, left.allSatisfy({ $0.item.is(ImportDeclSyntax.self) }) { files.insert(i) }
        }
        for i in names.files.indices where !files.contains(i) { try marks(i, gone, &cuts, files) }

        var edits: [FileEdit] = []
        for i in names.files.indices {
            if files.contains(i) { edits.append(FileEdit(new: names.files[i].path, text: names.files[i].text).reversed) } else if !cuts[i].isEmpty { edits.append(FileEdit(file: names.files[i].path, text: names.files[i].text, changes: try changes(cuts[i], i))) }
        }
        let names = Set(files.map { file(self.names.files[$0].path) })
        for (settings, found) in [(asked.config, asked.config.map { config($0.text, gone, type, names) }), (asked.tests, asked.tests.map { tests($0.text, gone) })] {
            guard let settings, let found, !found.isEmpty else { continue }
            let text = Array(settings.text.utf8)
            edits.append(FileEdit(file: settings.path, text: settings.text, changes: found.map { .init(at: $0.lowerBound, old: String(decoding: text[$0], as: UTF8.self), new: "") }))
        }
        try check(edits, root)
        guard let home = self.names.declarations(of: shown).first(where: { $0.isType && $0.scope == .everywhere })?.file else { throw Refusal(text: "\(shown) isn't at the top of a file. Delete the part in the code") }
        return .init(edits: edits, files: names.sorted(), type: type, shows: file(self.names.files[home].path), parts: gone.sorted())
    }

    private func one(_ lines: [Line], _ type: String, _ part: String) throws -> DeleteAnswer.Deleted {
        try checkNotEmpty(lines.map(\.item))
        var cuts: [Int: [Cut]] = [:]
        for line in lines { cuts[line.file, default: []].append(Cut(range: range(line.item), new: try content(of: made(line.item), type, in: line.item, line.file) ?? "")) }
        let edits = try cuts.sorted { $0.key < $1.key }.map { i, cuts in FileEdit(file: names.files[i].path, text: names.files[i].text, changes: try changes(cuts, i)) }
        try check(edits, try root(asked.code.map { ($0.path, $0.text) })!)
        return .init(edits: edits, files: [], type: type, shows: file(names.files[lines[0].file].path), parts: [part])
    }

    // the `Cup(…)` that a line starts with
    func made(_ item: CodeBlockItemSyntax) -> FunctionCallExprSyntax? {
        let base = steps(item).last.flatMap { $0.access.base.map(Syntax.init) } ?? Syntax(item.item)
        return base.as(FunctionCallExprSyntax.self)
    }

    // MARK: - what a use of it is

    // the struct, or an extension of it, that this name is the name of
    func ownCode(_ token: Syntax) -> Syntax? {
        if let own = token.parent?.as(StructDeclSyntax.self), own.name.id == token.id { return Syntax(own) }
        var node = token.parent
        while let at = node, at.is(IdentifierTypeSyntax.self) || at.is(MemberTypeSyntax.self) { node = at.parent }
        return node?.as(ExtensionDeclSyntax.self).map(Syntax.init)
    }

    // the call `Cup(…)` of this name
    func call(of token: Syntax) -> FunctionCallExprSyntax? {
        token.parent?.parent?.as(FunctionCallExprSyntax.self).flatMap { $0.calledExpression.id == token.parent?.id ? $0 : nil }
    }

    // the line of an assembly that is only this part, with what is done to it: `Cup(radius: 3).offset(z: 2)`. A property of
    // it, `Cup().lid`, is something else
    func line(_ start: Syntax?, called: Bool) -> CodeBlockItemSyntax? {
        guard var node = start, node.is(DeclReferenceExprSyntax.self) || node.is(MemberAccessExprSyntax.self) else { return nil }
        if called {
            guard let call = node.parent?.as(FunctionCallExprSyntax.self), call.calledExpression.id == node.id else { return nil }
            node = Syntax(call)
        }
        while let access = node.parent?.as(MemberAccessExprSyntax.self), access.base?.id == node.id {
            guard let call = access.parent?.as(FunctionCallExprSyntax.self), call.calledExpression.id == access.id else { return nil }
            node = Syntax(call)
        }
        guard let item = node.parent?.as(CodeBlockItemSyntax.self), isInAssembly(Syntax(item)) else { return nil }
        return item
    }

    // directly in the `body` of an assembly, or in an `if`, a loop or a container there
    private func isInAssembly(_ start: Syntax) -> Bool {
        var node = start
        while let up = node.parent {
            switch up.kind {
            case .codeBlockItemList, .codeBlockItem, .codeBlock, .ifExpr, .forStmt, .expressionStmt, .closureExpr: break
            case .memberAccessExpr: guard up.cast(MemberAccessExprSyntax.self).base?.id == node.id else { return false }
            case .functionCallExpr:
                let call = up.cast(FunctionCallExprSyntax.self)
                guard call.calledExpression.id == node.id || call.trailingClosure?.id == node.id && call.calledExpression.is(DeclReferenceExprSyntax.self) else { return false }
            case .accessorBlock:
                guard up.parent?.as(PatternBindingSyntax.self)?.pattern.trimmedDescription == "body" else { return false }
                var type = up.parent
                while let at = type, !at.is(MemberBlockSyntax.self) { type = at.parent }
                return SwiftNames.typeName(type?.parent).map(assemblies.contains) == true
            default: return false
            }
            node = up
        }
        return false
    }

    // `var cup = Cup()`, `let cup: Cup` or `var cup: Cup { … }`
    func holder(of token: Syntax, _ type: String) -> (name: TokenSyntax, item: Syntax, holds: ClosureExprSyntax?)? {
        var node = token.parent
        while let at = node, !at.is(VariableDeclSyntax.self) {
            if at.is(ClosureExprSyntax.self) || at.is(MemberBlockSyntax.self) { return nil }
            node = at.parent
        }
        guard let variable = node?.as(VariableDeclSyntax.self), variable.bindings.count == 1, let binding = variable.bindings.first,
              let name = binding.pattern.as(IdentifierPatternSyntax.self)?.identifier, let item = variable.parent, item.is(MemberBlockItemSyntax.self) || item.is(CodeBlockItemSyntax.self) else { return nil }
        var value = binding.initializer?.value, made: FunctionCallExprSyntax?
        while let at = value {
            if let call = at.as(FunctionCallExprSyntax.self) { made = call; value = call.calledExpression } else if let access = at.as(MemberAccessExprSyntax.self) {
                guard access.parent?.is(FunctionCallExprSyntax.self) == true else { return nil }  // `Cup().height` is a number of it, not the part
                value = access.base
            } else { break }
        }
        guard binding.typeAnnotation?.type.trimmedDescription == type || made?.calledExpression.trimmedDescription == type else { return nil }
        return (name, item, made?.trailingClosure)
    }

    private func used(_ i: Int, _ node: Syntax, _ name: String, _ why: String? = nil) -> StillUsed {
        let line = bytes[i][..<start(node)].count { $0 == 10 } + 1
        return StillUsed(text: "\(why ?? "\(name) is still used") in \(file(names.files[i].path)), line \(line). Change that first", place: .init(file: file(names.files[i].path), line: line))
    }

    // an assembly or a group with nothing in it isn't built; a container of the model's own can be empty
    private func checkNotEmpty(_ items: [CodeBlockItemSyntax]) throws {
        let gone = Set(items.map(\.id))
        for item in items {
            guard let list = item.parent?.as(CodeBlockItemListSyntax.self), list.allSatisfy({ gone.contains($0.id) || $0.item.is(DeclSyntax.self) }) else { continue }
            if let closure = list.parent?.as(ClosureExprSyntax.self), let called = closure.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.trimmedDescription {
                if !names.declarations(of: called).contains(where: \.isType), called != asked.parts.first(where: { $0.name == asked.part })?.owner { throw Refusal(text: "\(called) would have nothing left in it. Delete the part in the code") }
            } else if let block = list.parent?.as(AccessorBlockSyntax.self) {
                if items.contains(where: { $0.parent?.id == list.id && content($0) }) { continue }
                var type = block.parent
                while let at = type, !at.is(MemberBlockSyntax.self) { type = at.parent }
                throw Refusal(text: "\(SwiftNames.typeName(type?.parent) ?? "The assembly") would have nothing left in it. Delete the part in the code")
            }
        }
    }

    // whether a line is a container with parts in it, which stay
    private func content(_ item: CodeBlockItemSyntax) -> Bool {
        var node = Syntax(item.item)
        while true {
            if let call = node.as(FunctionCallExprSyntax.self) {
                if call.calledExpression.is(DeclReferenceExprSyntax.self) { return call.trailingClosure?.statements.isEmpty == false }
                node = Syntax(call.calledExpression)
            } else if let access = node.as(MemberAccessExprSyntax.self), let base = access.base { node = Syntax(base) } else { return false }
        }
    }

    // what a container holds takes its place, moved as the container was
    private func content(of call: FunctionCallExprSyntax?, _ type: String, in item: CodeBlockItemSyntax, _ i: Int) throws -> String? {
        guard let call, let closure = call.trailingClosure, !closure.statements.isEmpty, takesParts(type) else { return nil }
        guard call.additionalTrailingClosures.isEmpty, closure.signature == nil else { throw used(i, Syntax(call), type, "\(type) holds other parts") }
        var moves = "", node = Syntax(call)
        while let access = node.parent?.as(MemberAccessExprSyntax.self), let next = access.parent?.as(FunctionCallExprSyntax.self) {
            if Self.placing.contains(access.declName.baseName.text) { moves += text(i, access.period.positionAfterSkippingLeadingTrivia.utf8Offset..<end(next)) }
            node = Syntax(next)
        }
        let open = closure.leftBrace.endPositionBeforeTrailingTrivia.utf8Offset, close = closure.rightBrace.positionAfterSkippingLeadingTrivia.utf8Offset
        var inner = "", at = open
        for each in closure.statements {
            let isPart = each.item.is(FunctionCallExprSyntax.self) || each.item.is(DeclReferenceExprSyntax.self) || each.item.is(MemberAccessExprSyntax.self)
            guard moves.isEmpty || isPart || each.item.is(DeclSyntax.self) else { throw used(i, Syntax(each), type, "\(type) moves what is in it") }
            inner += text(i, at..<end(each.item)) + (isPart ? moves : "")
            at = end(each.item)
        }
        inner += text(i, at..<close)
        let deep = indent(i, start(closure.statements.first!)), outer = indent(i, start(item))
        return inner.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n" + deep, with: "\n" + outer)
    }

    // `@PartsBuilder var content: Parts`
    func takesParts(_ type: String) -> Bool {
        names.files.flatMap { $0.tree.statements }.compactMap { $0.item.as(StructDeclSyntax.self) }.filter { SwiftNames.plain($0.name) == type }
            .flatMap { $0.memberBlock.members }.compactMap { $0.decl.as(VariableDeclSyntax.self) }
            .contains { $0.attributes.trimmedDescription.contains("Builder") }
    }

    // MARK: - marks in comments

    // `// requirement: wall(cup, cap)` and `// color: cup, lid` lose the name; one with none left goes, with its number
    // unless that is read elsewhere
    private func marks(_ i: Int, _ gone: Set<String>, _ cuts: inout [[Cut]], _ files: Set<Int>) throws {
        let source = names.files[i], scan = scanSizes([source.path: source.text])
        let known = scan.requirements.map { ($0.parts, $0.line, $0.field) } + scan.colors.filter { $0.call != true }.map { ($0.parts, $0.line, $0.field) }
        for (at, comment) in names.comments(i) where !cuts[i].contains(where: { $0.range.contains(at) }) {
            let found: Substring
            if let mark = comment.firstMatch(of: /^\/\/\s*(?:code2cad:\s*)?requirement:?\s+(?:wall|gap)\s*\(([^)]*)\)/) { found = mark.1 }
            else if let mark = comment.firstMatch(of: /^\/\/\s*(?:code2cad:\s*)?colou?r:?\s+(\S.*?)\s*$/) { found = mark.1 } else { continue }
            let isColor = !comment.contains("("), items = found.split { $0 == "," || isColor && $0 == " " }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let line = bytes[i][..<at].count { $0 == 10 }
            guard let mark = known.first(where: { $0.0 == items && (0...2).contains($0.1 - line) }) else { continue }
            let left = items.filter { !$0.split(separator: "/").contains { gone.contains($0.trimmingCharacters(in: .whitespaces)) } }
            guard left.count < items.count else { continue }
            if !left.isEmpty {
                let from = at + comment.utf8.distance(from: comment.startIndex, to: found.startIndex)
                cuts[i].append(Cut(range: from..<from + found.utf8.count, new: left.joined(separator: found.contains(",") ? ", " : " ")))
                continue
            }
            let places = names.places(of: mark.2)
            guard let own = places.first(where: { $0.file == i && $0.token.parent?.is(IdentifierPatternSyntax.self) == true && bytes[i][..<start($0.token)].count { $0 == 10 } == mark.1 }) else { continue }
            var item = own.token.parent
            while let up = item, !up.is(CodeBlockItemSyntax.self), !up.is(MemberBlockItemSyntax.self) { item = up.parent }
            let isRead = places.contains { place in place.token != own.token && !files.contains(place.file) && !inside(cuts[place.file], Syntax(place.token)) }
            let comment = at..<at + comment.utf8.count
            if isRead || item?.children(viewMode: .sourceAccurate).first?.as(VariableDeclSyntax.self)?.bindings.count != 1 { cuts[i].append(Cut(range: comment)); continue }
            cuts[i].append(Cut(range: line == mark.1 ? range(item!) : comment.lowerBound..<end(item!)))
        }
    }

    // MARK: - code2cad.json and simulation.json

    private func names(_ text: String?, _ gone: Set<String>) -> Bool {
        text.map { $0.components(separatedBy: "/").contains { gone.contains($0.trimmingCharacters(in: .whitespaces)) } } == true
    }
    private func which(_ list: JSONNode, _ isGone: (JSONNode) -> Bool) -> Set<Int> { Set(list.entries.indices.filter { isGone(list.entries[$0].value) }) }

    private func config(_ text: String, _ gone: Set<String>, _ type: String, _ files: Set<String>) -> [Range<Int>] {
        let all = JSONNode.parse(text)
        var cuts: [Range<Int>] = []
        if let parts = all["parts"] { cuts += parts.without(which(parts) { names($0["match"]?.text, gone) }) }
        if let groups = all["groups"] { cuts += groups.without(which(groups) { $0.text == type }) }
        for key in ["touching", "pressed", "skip"] { if let pairs = all["clearance"]?[key] { cuts += pairs.without(which(pairs) { names($0.text, gone) }) } }
        if let layers = all["layers"] {
            let own = try? Regex("\\b(struct|extension)\\s+\(NSRegularExpression.escapedPattern(for: type))\\b")
            // a layer of only this part
            let empty = which(layers) { layer in layer["parts"].map { !$0.entries.isEmpty && which($0) { names($0.text, gone) }.count == $0.entries.count } == true }
            cuts += layers.without(empty)
            for (n, layer) in layers.entries.enumerated() where !empty.contains(n) {
                if let parts = layer.value["parts"] { cuts += parts.without(which(parts) { names($0.text, gone) }) }
                // its file and what to look for in it go together
                if let code = layer.value["code"], code.entries.contains(where: { $0.value.text.map { files.contains($0) || own.map($0.contains) == true } == true }) {
                    let at = layer.value.entries.firstIndex { $0.key == "code" }!
                    cuts += layer.value.without([at])
                }
            }
        }
        return cuts
    }

    private func tests(_ text: String, _ gone: Set<String>) -> [Range<Int>] {
        let all = JSONNode.parse(text)
        func keys(_ object: JSONNode) -> Set<Int> { Set(object.entries.indices.filter { object.entries[$0].key.map(gone.contains) == true }) }
        var cuts = all["materials"].map { $0.without(keys($0)) } ?? []
        guard let tests = all["tests"] else { return cuts }
        let own = which(tests) { $0["part"]?.text.map(gone.contains) == true }
        cuts += tests.without(own)
        for (n, test) in tests.entries.enumerated() where !own.contains(n) {
            if let clear = test.value.entries.firstIndex(where: { $0.key == "clear" && $0.value.text.map(gone.contains) == true }) { cuts += test.value.without([clear]) }
            if let supports = test.value["supports"] { cuts += supports.without(keys(supports)) }
        }
        return cuts
    }

    // MARK: - places in a file

    func start(_ node: some SyntaxProtocol) -> Int { node.positionAfterSkippingLeadingTrivia.utf8Offset }
    func end(_ node: some SyntaxProtocol) -> Int { node.endPositionBeforeTrailingTrivia.utf8Offset }
    func range(_ node: some SyntaxProtocol) -> Range<Int> { start(node)..<end(node) }
    func inside(_ cuts: [Cut], _ node: Syntax) -> Bool { cuts.contains { $0.new.isEmpty && $0.range.contains(start(node)) } }
    func text(_ i: Int, _ range: Range<Int>) -> String { String(decoding: bytes[i][range], as: UTF8.self) }
    func file(_ path: String) -> String { (path as NSString).lastPathComponent }
    private func lineStart(_ i: Int, _ at: Int) -> Int { bytes[i][..<at].lastIndex(of: 10).map { $0 + 1 } ?? 0 }
    // past the end of the line
    private func lineEnd(_ i: Int, _ at: Int) -> Int { bytes[i][at...].firstIndex(of: 10).map { $0 + 1 } ?? bytes[i].count }
    private func indent(_ i: Int, _ at: Int) -> String { String(text(i, lineStart(i, at)..<at).prefix { $0 == " " || $0 == "\t" }) }

    // whole lines where nothing else is on them, with the comment beside and right above, and one blank line of two
    private func changes(_ cuts: [Cut], _ i: Int) throws -> [FileEdit.Change] {
        let size = bytes[i].count
        func line(_ at: Int) -> String { text(i, at..<lineEnd(i, at)).trimmingCharacters(in: .whitespacesAndNewlines) }
        var ranges = cuts.map { cut -> Cut in
            guard cut.new.isEmpty else { return cut }
            var (from, to) = (cut.range.lowerBound, cut.range.upperBound)
            let rest = text(i, to..<lineEnd(i, to)).trimmingCharacters(in: .whitespacesAndNewlines)
            let isAlone = text(i, lineStart(i, from)..<from).allSatisfy(\.isWhitespace)
            guard rest.isEmpty || rest.hasPrefix("//") else {
                while to < size, bytes[i][to] == 32 { to += 1 }  // `{ Cup(); Cap() }`
                return Cut(range: from..<to)
            }
            guard isAlone else {
                while from > 0, bytes[i][from - 1] == 32 { from -= 1 }  // a comment after code
                return Cut(range: from..<to)
            }
            (from, to) = (lineStart(i, from), lineEnd(i, to))
            // a comment above several lines is for all of them
            let next = to < size ? line(to) : ""
            if next.isEmpty || next.hasPrefix("}") {
                while from > 0, case let above = lineStart(i, from - 1), line(above).hasPrefix("//") { from = above }
            }
            let above = from > 0 ? line(lineStart(i, from - 1)) : ""
            if to < size, next.isEmpty, above.isEmpty || above.hasSuffix("{") { to = lineEnd(i, to) } else if above.isEmpty, from > 0, to >= size || next.hasPrefix("}") { from = lineStart(i, from - 1) }
            return Cut(range: from..<to)
        }.sorted { ($0.range.lowerBound, -$0.range.upperBound) < ($1.range.lowerBound, -$1.range.upperBound) }
        var joined: [Cut] = []
        for cut in ranges {
            guard let last = joined.last, cut.range.lowerBound < last.range.upperBound else { joined.append(cut); continue }
            guard last.new.isEmpty, cut.new.isEmpty || cut.range.upperBound <= last.range.upperBound else { throw Refusal(text: "The part is in itself. Delete it in the code") }
            joined[joined.count - 1].range = last.range.lowerBound..<max(last.range.upperBound, cut.range.upperBound)
        }
        ranges = joined
        return ranges.map { .init(at: $0.range.lowerBound, old: text(i, $0.range), new: $0.new) }
    }

    // MARK: - the model after it

    func root(_ code: [(String, String)]) throws -> ModelRoot? {
        let named = asked.config.flatMap { try? JSONDecoder().decode(Config.self, from: Data($0.text.utf8)) }?.model
        return try ModelRoot.find(in: Dictionary(code.filter { file($0.0) != "main.swift" }, uniquingKeysWith: { a, _ in a }), named: named)
    }

    private func check(_ edits: [FileEdit], _ before: ModelRoot) throws {
        let refusal = Refusal(text: "The part can't be taken out cleanly. Delete it in the code")
        var code: [(String, String)] = []
        for source in asked.code {
            guard let edit = edits.first(where: { $0.file == source.path }) else { code.append((source.path, source.text)); continue }
            guard let text = edit.applied(to: source.text) else { throw refusal }
            if edit.after.isEmpty { continue }
            guard !Parser.parse(source: text).hasError else { throw refusal }
            code.append((source.path, text))
        }
        for settings in [asked.config, asked.tests].compactMap({ $0 }) {
            guard let edit = edits.first(where: { $0.file == settings.path }) else { continue }
            guard let text = edit.applied(to: settings.text), let data = text.data(using: .utf8), (try? JSONSerialization.jsonObject(with: data)) != nil else { throw refusal }
            if settings.path == asked.config?.path { guard (try? JSONDecoder().decode(Config.self, from: data)) != nil else { throw refusal } }
        }
        guard (try? root(code)) == before else { throw Refusal(text: "Studio would show another model without it. Delete it in the code") }
    }
}
