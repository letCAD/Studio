import StudioCore
import Foundation
import SwiftParser
import SwiftSyntax

// Makes a part one that is only shown, with `.ghost()` at the end of its line in the assembly, or one that is made again,
// without it. Of several of one struct the others stay as they are. Nothing is written here, the answer is the edits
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
        let declared = names.declarations(of: type).filter(\.isType)
        guard declared.count == 1, declared[0].scope == .everywhere else { throw Refusal(text: "\(type) isn't a struct of this model. Change its line in the assembly") }

        let (lines, every) = try ownLines(of: part), first = lines[0]
        // those a pattern makes are one line, so they change together
        let all = every.count > 1 ? [part.name] : Set(asked.parts.filter { $0.owner == type }.map(\.name))
        guard !isMade || type != shown && !asked.printed.allSatisfy(all.contains) else { throw Refusal(text: "It's the only part you make, so there would be nothing left to make") }
        // references without a name are one part, so the second one keeps its own
        let base = partName(ofType: type), named = part.name == base || every.count == 1 ? ".ghost()" : ".ghost(\"\(part.name)\")"

        var changes: [Int: [FileEdit.Change]] = [:]
        for line in lines {
            let (i, item) = (line.file, line.item)
            if takesParts(type), holdsParts(item, type) { throw Refusal(text: "\(type) holds other parts, which would change with it. Change it in the code") }
            var up = item.parent
            while let at = up, !at.is(AccessorBlockSyntax.self) {
                if at.is(ClosureExprSyntax.self) { throw Refusal(text: "It's inside \(at.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.trimmedDescription ?? "another part"), so it can't be changed on its own") }
                up = at.parent
            }
            let steps = steps(item), ghosts = steps.filter { $0.name == "ghost" }
            if isMade {
                if !ghosts.isEmpty { continue }
                if steps.contains(where: { $0.name == "part" }) { throw Refusal(text: "It has a name from .part(…). Write .ghost(…) with that name instead, in the code") }
                changes[i, default: []].append(.init(at: end(item.item), old: "", new: named))
            }
            for ghost in isMade ? [] : ghosts {
                guard ghost.call.arguments.isEmpty || part.name.hasPrefix(base + "-") && ghost.call.arguments.trimmedDescription == "\"\(part.name)\"", ghost.call.trailingClosure == nil, let base = ghost.access.base else { throw Refusal(text: "Its .ghost(…) also gives a name or a colour. Change it in the code") }
                let range = end(base)..<end(ghost.call), old = text(i, range)
                guard !old.contains("//"), !old.contains("/*") else { throw Refusal(text: "There is a comment before its .ghost(). Change it in the code") }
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

    // `Container { … }`, or a property that is one
    private func holdsParts(_ item: CodeBlockItemSyntax, _ type: String) -> Bool {
        if let made = made(item) { return made.trailingClosure != nil }
        return names.references(toGlobalType: type).contains { holder(of: Syntax($0.token), type)?.holds != nil }
    }

    // the calls on a line, from the last to the first: offset, ghost
    func steps(_ item: CodeBlockItemSyntax) -> [(name: String, call: FunctionCallExprSyntax, access: MemberAccessExprSyntax)] {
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
