import Code2CADCore
import Foundation
import SwiftParser
import SwiftSyntax

// Adds a part to a model: a file with its struct, and a line in the assembly that is shown, beside what is there. A model
// that is one solid gets an assembly of the two. Nothing is written here, the answer is the edits
public func addPart(_ asked: AddRequest) -> AddAnswer {
    do { return try Adding(asked).answer() } catch let refusal as Refusal { return AddAnswer(problem: refusal.text) } catch { return AddAnswer(problem: "\(error)") }
}

// an assembly of copies of the only solid there is
func assemble(_ lines: [String], of solid: String, named: String, imports: String, _ asked: AddRequest) throws -> (edits: [FileEdit], shown: String) {
    let adding = Adding(asked)
    guard case .alone(let home, _) = try adding.place() else { throw Refusal(text: "\(solid) isn't the only solid. Change it in the code") }
    let made = try adding.assembly(lines, named: named, imports: imports, home: home)
    try adding.check(made.edits, shows: made.shown)
    return made
}

private struct Adding {
    enum Place {
        case assembly(file: Int, body: CodeBlockItemListSyntax, block: AccessorBlockSyntax)
        case alone(file: Int, solid: String)
    }
    let asked: AddRequest
    let names: SwiftNames

    init(_ asked: AddRequest) {
        self.asked = asked
        names = SwiftNames(asked.code.map { ($0.path, $0.text) }, module: asked.module)
    }

    func answer() throws -> AddAnswer {
        if let broken = names.files.first(where: { $0.tree.hasError }) { throw Refusal(text: "\(file(broken.path)) has a mistake in it, fix that first") }
        let place = try place()
        guard let shape = asked.shape else {
            return AddAnswer(names: Dictionary(uniqueKeysWithValues: AddRequest.Shape.allCases.map { ($0.rawValue, free($0 == .cube ? "Cube" : "Rod")) }))
        }
        let type = try Renaming.typeName(asked.name ?? "")
        if let problem = problem(with: type) { throw Refusal(text: problem) }
        return AddAnswer(added: try add(shape, type, to: place))
    }

    // MARK: - its name

    private func problem(with type: String) -> String? {
        if asked.taken.contains(type) { return "\(type) is one of letCAD's own names" }
        if studioNames.contains(type) { return "Studio needs the name \(type) itself" }
        if SwiftColors.systemGlobals.contains(type) { return "\(type) is one of Swift's own names" }
        let part = partName(ofType: type)
        if asked.parts.contains(part) { return "There is already a part called \(partLabel(part))" }
        if names.uses(type) { return "The code already uses the name \(type)" }
        return fileExists(type) ? "There is already a \(type).swift" : nil
    }

    private func free(_ base: String) -> String {
        (1...).lazy.map { $0 == 1 ? base : "\(base)\($0)" }.first { problem(with: $0) == nil }!
    }

    private func fileExists(_ name: String) -> Bool { asked.code.contains { file($0.path).lowercased() == "\(name).swift".lowercased() } }

    // MARK: - where it goes

    private func root(_ code: [(String, String)], _ config: String?) throws -> ModelRoot? {
        let named = config.flatMap { try? JSONDecoder().decode(Config.self, from: Data($0.utf8)) }?.model
        return try ModelRoot.find(in: Dictionary(code.filter { file($0.0) != "main.swift" }, uniquingKeysWith: { a, _ in a }), named: named)
    }

    func place() throws -> Place {
        guard let root = try root(asked.code.map { ($0.path, $0.text) }, asked.config?.text) else { throw Refusal(text: "There is no model to add it to") }
        guard case .solid(let name) = root else { throw Refusal(text: "This model is put together by a build function. Add the part in the code") }
        var home: Int?, isAssembly = false, bodies: [(Int, PatternBindingSyntax)] = []
        for (i, source) in names.files.enumerated() {
            for item in source.tree.statements {
                let members: MemberBlockSyntax, kinds: InheritanceClauseSyntax?
                if let type = item.item.as(StructDeclSyntax.self), SwiftNames.plain(type.name) == name {
                    (home, members, kinds) = (i, type.memberBlock, type.inheritanceClause)
                } else if let more = item.item.as(ExtensionDeclSyntax.self), more.extendedType.trimmedDescription == name {
                    (members, kinds) = (more.memberBlock, more.inheritanceClause)
                } else { continue }
                if kinds?.inheritedTypes.contains(where: { $0.type.trimmedDescription.split { !($0.isLetter || $0.isNumber) }.contains("Assembly") }) == true { isAssembly = true }
                for binding in members.members.compactMap({ $0.decl.as(VariableDeclSyntax.self) }).flatMap(\.bindings) where binding.pattern.trimmedDescription == "body" { bodies.append((i, binding)) }
            }
        }
        guard let home else { throw Refusal(text: "\(name) isn't at the top of a file. Add the part in the code") }
        guard isAssembly else { return .alone(file: home, solid: name) }
        let plain = Refusal(text: "The body of \(name) isn't a plain list of parts. Add it in the code")
        guard bodies.count == 1, let block = bodies[0].1.accessorBlock, case .getter(let list) = block.accessors else { throw plain }
        guard !list.contains(where: { $0.item.is(ReturnStmtSyntax.self) || $0.item.is(GuardStmtSyntax.self) || $0.item.is(ThrowStmtSyntax.self) }) else { throw plain }
        return .assembly(file: bodies[0].0, body: list, block: block)
    }

    // MARK: - the edits

    private func add(_ shape: AddRequest.Shape, _ type: String, to place: Place) throws -> AddAnswer.Added {
        // 10 mm or a little more between them
        let half = shape == .cube ? 20.0 : 10.0
        guard asked.right.isFinite, abs(asked.right) < 1e6 else { throw Refusal(text: "Wait until the model is built, then try again") }
        let call = "\(type)().offset(x: \(Int(((asked.right + 10 + half) / 5).rounded(.up) * 5)))"
        var edits: [FileEdit] = [], shown: String, home: Int
        switch place {
        case .assembly(let i, let list, let block):
            home = i
            guard case .solid(let name)? = try root(asked.code.map { ($0.path, $0.text) }, asked.config?.text) else { throw Refusal(text: "There is no model to add it to") }
            shown = name
            edits.append(FileEdit(file: names.files[i].path, text: names.files[i].text, changes: try line(call, in: names.files[i].text, list, block)))
        case .alone(let i, let solid):
            home = i
            let made = try assembly([solid + "()", call], named: "\(solid)And\(type)", home: i)
            shown = made.shown
            edits += made.edits
        }
        let own = beside(home, type)
        edits.append(FileEdit(new: own, text: text(shape, type)))
        try check(edits, shows: shown)
        return .init(edits: edits, part: partName(ofType: type), file: file(own))
    }

    // a file with an assembly of these lines, which is then the model that is shown
    func assembly(_ lines: [String], named: String, imports: String = "LetCAD", home: Int) throws -> (edits: [FileEdit], shown: String) {
        let shown = (1...).lazy.map { named + ($0 == 1 ? "" : "\($0)") }.first { problem(with: $0) == nil }!
        let name = fileExists("Assembly") ? shown : "Assembly"
        var edits = [FileEdit(new: beside(home, name), text: """
            import \(imports)

            struct \(shown): Assembly {
                var body: some Assembly {
            \(lines.map { "        \($0)" }.joined(separator: "\n"))
                }
            }

            """)]
        if let config = asked.config, let model = JSONText.all(in: config.text).first(where: { !$0.isKey && $0.path == ["model"] }) {
            edits.append(FileEdit(file: config.path, text: config.text, changes: [.init(at: model.at, old: model.written, new: shown)]))
        }
        return (edits, shown)
    }

    private func text(_ shape: AddRequest.Shape, _ type: String) -> String {
        let (sizes, body) = switch shape {
        case .cube: (["side = 40  // 10...80"], "Box(side)")
        case .cylinder: (["diameter = 20  // 5...100", "height = 40  // 5...100"], "Cylinder(d: diameter, h: height)")
        }
        return """
            import LetCAD

            struct \(type): Solid {

            \(sizes.map { "    var \($0)" }.joined(separator: "\n"))

                var body: some Solid {
                    \(body)
                        .color("\(color())")
                }
            }

            """
    }

    // the one least like those in the code
    private func color() -> String {
        func parts(_ hex: Substring) -> [Double] { let n = Int(hex, radix: 16) ?? 0; return [n >> 16, n >> 8 & 255, n & 255].map(Double.init) }
        let used = (asked.code + [asked.config].compactMap { $0 }).flatMap { $0.text.matches(of: /#([0-9a-fA-F]{6})\b/).map { parts($0.1) } }
        func distance(_ hex: String) -> Double { used.map { zip($0, parts(hex.dropFirst())).map { ($0 - $1) * ($0 - $1) }.reduce(0, +) }.min() ?? 0 }
        let offered = ["#e8994a", "#5b8ec4", "#5fae7b", "#c95d63", "#8e7cc3", "#f2b500", "#4bb3b3", "#d977a8"]
        return offered.dropFirst().reduce(offered[0]) { distance($1) > distance($0) ? $1 : $0 }
    }

    // a line of its own after the last one in the body, whose braces may be on one line
    private func line(_ call: String, in text: String, _ list: CodeBlockItemListSyntax, _ block: AccessorBlockSyntax) throws -> [FileEdit.Change] {
        let bytes = Array(text.utf8), end = text.contains("\r\n") ? "\r\n" : "\n"
        func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
        func indent(_ at: Int) -> String {
            let start = bytes[..<at].lastIndex(of: 10).map { $0 + 1 } ?? 0
            return string(start..<(bytes[start...].firstIndex { $0 != 32 && $0 != 9 } ?? start))
        }
        let open = block.leftBrace.endPositionBeforeTrailingTrivia.utf8Offset, close = block.rightBrace.positionAfterSkippingLeadingTrivia.utf8Offset
        let outer = indent(open)
        guard let first = list.first, let last = list.last else {
            guard isBlank(string(open..<close)) else { throw Refusal(text: "The assembly has only a comment in it. Add the part in the code") }
            return [.init(at: open, old: string(open..<close), new: "\(end)\(outer)    \(call)\(end)\(outer)")]
        }
        let start = first.positionAfterSkippingLeadingTrivia.utf8Offset, finish = last.endPositionBeforeTrailingTrivia.utf8Offset
        var changes: [FileEdit.Change] = []
        let before = string(open..<start), opens = !before.contains(where: \.isNewline)
        let inner = opens ? outer + "    " : indent(start)
        if opens, isBlank(before) { changes.append(.init(at: open, old: before, new: end + inner)) }
        let after = string(finish..<close)
        if after.contains(where: \.isNewline) {
            var at = bytes[finish...].firstIndex(of: 10)!
            if at > finish, bytes[at - 1] == 13 { at -= 1 }
            changes.append(.init(at: at, old: "", new: end + inner + call))
        } else {
            guard isBlank(after) else { throw Refusal(text: "The part can't be placed after what is in the assembly. Add it in the code") }
            changes.append(.init(at: finish, old: after, new: end + inner + call + end + outer))
        }
        return changes
    }

    // what was written is one statement more in Swift's eyes too, and the model that is opened is the one with it
    func check(_ edits: [FileEdit], shows: String) throws {
        var texts = Dictionary(uniqueKeysWithValues: asked.code.map { ($0.path, $0.text) }), config = asked.config?.text
        for edit in edits {
            guard let text = edit.applied(to: edit.before.isEmpty ? "" : edit.file == asked.config?.path ? config ?? "" : texts[edit.file] ?? "") else { throw Refusal(text: "The part can't be added here") }
            if edit.file == asked.config?.path { config = text; continue }
            let (old, new) = (Parser.parse(source: texts[edit.file] ?? ""), Parser.parse(source: text))
            guard !new.hasError, edit.before.isEmpty || calls(new) == calls(old) + 2 else { throw Refusal(text: "The part can't be placed after what is in the assembly. Add it in the code") }
            texts[edit.file] = text
        }
        guard try root(texts.map { ($0.key, $0.value) }, config) == .solid(shows) else { throw Refusal(text: "Studio would go on showing the old model. Add the part in the code") }
    }

    private func calls(_ node: some SyntaxProtocol) -> Int {
        node.children(viewMode: .sourceAccurate).reduce(node.is(FunctionCallExprSyntax.self) ? 1 : 0) { $0 + calls($1) }
    }

    private func beside(_ i: Int, _ name: String) -> String { (names.files[i].path as NSString).deletingLastPathComponent + "/\(name).swift" }
    private func file(_ path: String) -> String { (path as NSString).lastPathComponent }
}
