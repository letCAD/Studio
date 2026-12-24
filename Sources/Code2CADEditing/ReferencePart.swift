import Code2CADCore
import Foundation
import SwiftParser
import SwiftSyntax

// Makes a part one that is only shown, with `.ghost()` at the end of its lines in the assemblies, or one that is made again,
// without it. Nothing is written here, the answer is the edits
public func referencePart(_ asked: DeleteRequest) -> ReferenceAnswer {
    do { return ReferenceAnswer(changed: try Deleting(asked).refer()) } catch let refusal as Refusal { return ReferenceAnswer(problem: refusal.text) } catch { return ReferenceAnswer(problem: "\(error)") }
}

extension Deleting {
    func refer() throws -> ReferenceAnswer.Changed {
        if let broken = names.files.first(where: { $0.tree.hasError }) { throw Refusal(text: "\(file(broken.path)) has a mistake in it, fix that first") }
        guard let part = asked.parts.first(where: { $0.name == asked.part }) else { throw Refusal(text: "Wait until the model is built, then try again") }
        guard case .solid(let shown)? = try root(asked.code.map { ($0.path, $0.text) }) else { throw Refusal(text: "This model is put together by a build function. Change it in the code") }
        let isMade = asked.printed.contains(part.name)
        guard let type = part.owner, !type.isEmpty else { throw Refusal(text: "Studio can't tell which code makes this part. Change it in the code") }
        let all = Set(asked.parts.filter { $0.owner == type }.map(\.name))
        guard !isMade || type != shown && !asked.printed.allSatisfy(all.contains) else { throw Refusal(text: "It's the only part you make, so there would be nothing left to make") }
        let declared = names.declarations(of: type).filter(\.isType)
        guard declared.count == 1, declared[0].scope == .everywhere else { throw Refusal(text: "\(type) isn't a struct of this model. Change its line in the assembly") }

        // its lines, also by a property that holds it
        var lines: [(file: Int, item: CodeBlockItemSyntax)] = [], seen: Set<SyntaxIdentifier> = []
        for (i, token) in names.references(toGlobalType: type) where ownCode(Syntax(token)) == nil {
            if let item = line(token.parent, called: true) {
                if let call = call(of: Syntax(token)), call.trailingClosure != nil, takesParts(type) { throw Refusal(text: "\(type) holds other parts, which would change with it. Change it in the code") }
                lines.append((i, item))
            } else if let holder = holder(of: Syntax(token), type), seen.insert(holder.item.id).inserted, let name = names.declarations(of: SwiftNames.plain(holder.name)).first(where: { $0.token == holder.name }) {
                let mine = names.references(to: name).compactMap { use in line(use.node, called: false).map { (use.file, $0) } }
                if holder.holds != nil, takesParts(type), !mine.isEmpty { throw Refusal(text: "\(type) holds other parts, which would change with it. Change it in the code") }
                lines += mine
            }
        }
        guard let first = lines.first else { throw Refusal(text: "\(type) has no line of its own in the assembly. Change it in the code") }

        var changes: [Int: [FileEdit.Change]] = [:]
        for (i, item) in lines {
            var up = item.parent
            while let at = up, !at.is(AccessorBlockSyntax.self) {
                if at.is(ClosureExprSyntax.self) { throw Refusal(text: "It's inside \(at.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.trimmedDescription ?? "another part"), so it can't be changed on its own") }
                up = at.parent
            }
            let steps = steps(item), ghosts = steps.filter { $0.name == "ghost" }
            if isMade {
                if !ghosts.isEmpty { continue }
                if steps.contains(where: { $0.name == "part" }) { throw Refusal(text: "It has a name from .part(…). Write .ghost(…) with that name instead, in the code") }
                changes[i, default: []].append(.init(at: end(item.item), old: "", new: ".ghost()"))
            }
            for ghost in isMade ? [] : ghosts {
                guard ghost.call.arguments.isEmpty, ghost.call.trailingClosure == nil, let base = ghost.access.base else { throw Refusal(text: "Its .ghost(…) also gives a name or a colour. Change it in the code") }
                let range = end(base)..<end(ghost.call), old = text(i, range)
                guard old.filter({ !$0.isWhitespace }) == ".ghost()" else { throw Refusal(text: "There is a comment before its .ghost(). Change it in the code") }
                changes[i, default: []].append(.init(at: range.lowerBound, old: old, new: ""))
            }
        }
        guard !changes.isEmpty else { throw Refusal(text: isMade ? "It's already a reference in the code. Wait until the model is built" : "Its .ghost() isn't on its line in the assembly. Change it in the code") }

        let edits = changes.sorted { $0.key < $1.key }.map { FileEdit(file: names.files[$0.key].path, text: names.files[$0.key].text, changes: $0.value) }
        for edit in edits {
            guard let text = edit.applied(to: asked.code.first { $0.path == edit.file }!.text), !Parser.parse(source: text).hasError else { throw Refusal(text: "Its line can't be changed cleanly. Change it in the code") }
        }
        return .init(edits: edits, isReference: isMade, place: .init(file: file(names.files[first.file].path), line: bytes[first.file][..<start(first.item)].count { $0 == 10 } + 1), notes: isMade ? notes(all) : [])
    }

    // the calls on a line, from the last to the first: offset, ghost
    private func steps(_ item: CodeBlockItemSyntax) -> [(name: String, call: FunctionCallExprSyntax, access: MemberAccessExprSyntax)] {
        var found: [(String, FunctionCallExprSyntax, MemberAccessExprSyntax)] = [], node = Syntax(item.item)
        while let call = node.as(FunctionCallExprSyntax.self), let access = call.calledExpression.as(MemberAccessExprSyntax.self), let base = access.base {
            found.append((access.declName.baseName.text, call, access))
            node = Syntax(base)
        }
        return found
    }

    // only parts that are made have their walls checked, and are tested
    private func notes(_ gone: Set<String>) -> [String] {
        let code = Dictionary(asked.code.map { (($0.path as NSString).lastPathComponent, $0.text) }, uniquingKeysWith: { a, _ in a })
        var notes = scanSizes(code).requirements.filter { $0.check == .wall && $0.parts.contains(where: gone.contains) }.map { "The requirement “\($0.label)” still names it, and only checks parts you make" }
        if let tests = asked.tests, let list = JSONNode.parse(tests.text)["tests"], list.entries.contains(where: { $0.value["part"]?.text.map(gone.contains) == true }) { notes.append("It still has a saved test") }
        return notes
    }
}
