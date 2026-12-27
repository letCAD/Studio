import SwiftParser
import SwiftSyntax

// The model's Swift files as syntax trees, and what a name in them refers to. It follows Swift's own lookup, from the
// inside out, for one name at a time; what it can't follow without a compiler, such as a member inherited from another
// package, isn't something a model's own struct is hidden by
struct SwiftNames {
    struct File {
        let path, text: String
        let tree: SourceFileSyntax
    }
    enum Scope: Hashable {
        case everywhere
        case type(String)  // the members of a type and of its extensions
        case node(SyntaxIdentifier)
    }
    struct Declared {
        let token: TokenSyntax
        let file: Int
        let isType: Bool
        let scope: Scope
    }
    private enum Role {
        case declares(isType: Bool, from: Syntax)
        case enumCase
        case refers(isType: Bool)
        case refersToGlobal  // written with the module's name: `bottle.Cap`
        case other  // a label, or a member of something: `.Cap`, `x.Cap`
    }

    let files: [File]
    let module: String

    init(_ files: [(path: String, text: String)], module: String) {
        self.files = files.map { File(path: $0.path, text: $0.text, tree: Parser.parse(source: $0.text)) }
        self.module = module
    }

    static func plain(_ token: TokenSyntax) -> String {
        let text = token.text
        return text.count > 2 && text.hasPrefix("`") && text.hasSuffix("`") ? String(text.dropFirst().dropLast()) : text
    }

    private func tokens(_ name: String) -> [(file: Int, token: TokenSyntax)] {
        files.enumerated().flatMap { i, file in
            file.text.contains(name) ? file.tree.tokens(viewMode: .sourceAccurate).filter { Self.plain($0) == name }.map { (i, $0) } : []
        }
    }

    // where something of this name is declared: types, functions, variables, parameters
    func declarations(of name: String) -> [Declared] {
        tokens(name).compactMap { file, token in
            guard case .declares(let isType, let from) = role(of: token) else { return nil }
            return Declared(token: token, file: file, isType: isType, scope: scope(of: from, generic: token.parent?.is(GenericParameterSyntax.self) == true))
        }
    }

    // whether the name means anything in this code, declared here or not
    func uses(_ name: String) -> Bool {
        tokens(name).contains { _, token in if case .other = role(of: token) { false } else { true } }
    }

    // every place that means the type declared outside all others, its own declaration among them
    func references(toGlobalType name: String) -> [(file: Int, token: TokenSyntax)] {
        let declared = declarations(of: name)
        let types = Set(declared.filter(\.isType).map(\.scope)), all = Set(declared.map(\.scope))
        return tokens(name).filter { _, token in
            switch role(of: token) {
            case .declares(true, let from): scope(of: from, generic: token.parent?.is(GenericParameterSyntax.self) == true) == .everywhere
            case .refersToGlobal: true
            // a variable doesn't hide a type where only a type can be: `let Cup: Cup`
            case .refers(let isType): nearest(Syntax(token), in: isType ? types : all) == .everywhere
            default: false
            }
        }
    }

    // every place that means this variable: by its name, by `self.name`, or as a member of something else, which may
    // be another thing of the same name
    func references(to variable: Declared) -> [(file: Int, node: Syntax)] {
        let name = Self.plain(variable.token), all = Set(declarations(of: name).map(\.scope))
        return tokens(name).compactMap { file, token -> (Int, Syntax)? in
            guard token != variable.token, let parent = token.parent else { return nil }
            if case .refers = role(of: token) { return nearest(Syntax(token), in: all) == variable.scope ? (file, parent) : nil }
            guard case .type(let owner) = variable.scope else { return nil }
            if parent.parent?.is(KeyPathPropertyComponentSyntax.self) == true { return (file, parent) }
            // given to the type's init: `Case(cup: …)`
            if let argument = parent.as(LabeledExprSyntax.self), argument.label == token {
                return argument.parent?.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.trimmedDescription == owner ? (file, parent) : nil
            }
            guard let access = parent.parent?.as(MemberAccessExprSyntax.self), access.declName.id == parent.id, let base = access.base?.as(DeclReferenceExprSyntax.self)?.baseName else {
                return parent.parent?.as(MemberAccessExprSyntax.self).flatMap { $0.declName.id == parent.id && $0.base != nil ? (file, Syntax($0)) : nil }
            }
            if base.text == "self" { return nearest(Syntax(token), in: [variable.scope]) == variable.scope ? (file, Syntax(access)) : nil }
            return base.text.first?.isUppercase == true ? nil : (file, Syntax(access))
        }
    }

    // every place this word is in the code, whatever it means there
    func places(of name: String) -> [(file: Int, token: TokenSyntax)] { tokens(name) }

    // the innermost of these scopes around a place
    private func nearest(_ place: Syntax, in scopes: Set<Scope>) -> Scope? {
        var node: Syntax? = place
        while let at = node {
            if scopes.contains(.node(at.id)) { return .node(at.id) }
            if at.is(MemberBlockSyntax.self), let owner = Self.typeName(at.parent), scopes.contains(.type(owner)) { return .type(owner) }
            node = at.parent
        }
        return scopes.contains(.everywhere) ? .everywhere : nil
    }

    private func role(of token: TokenSyntax) -> Role {
        guard let parent = token.parent else { return .other }
        func named(_ name: TokenSyntax, _ isType: Bool) -> Role { name == token ? .declares(isType: isType, from: parent.parent ?? parent) : .other }
        switch parent.as(SyntaxEnum.self) {
        case .structDecl(let d): return named(d.name, true)
        case .classDecl(let d): return named(d.name, true)
        case .enumDecl(let d): return named(d.name, true)
        case .actorDecl(let d): return named(d.name, true)
        case .protocolDecl(let d): return named(d.name, true)
        case .typeAliasDecl(let d): return named(d.name, true)
        case .associatedTypeDecl(let d): return named(d.name, true)
        case .genericParameter(let d): return named(d.name, true)
        case .functionDecl(let d): return named(d.name, false)
        case .macroDecl(let d): return named(d.name, false)
        case .enumCaseElement: return .enumCase
        case .identifierPattern: return .declares(isType: false, from: parent)
        case .functionParameter(let p): return named(p.secondName ?? p.firstName, false)
        case .closureParameter(let p): return named(p.secondName ?? p.firstName, false)
        case .closureShorthandParameter(let p): return named(p.name, false)
        case .closureCapture(let c): return named(c.name, false)
        case .identifierType: return .refers(isType: true)
        case .memberType(let t): return t.baseType.as(IdentifierTypeSyntax.self).map { Self.plain($0.name) } == module ? .refersToGlobal : .other
        case .declReferenceExpr:
            if parent.parent?.is(KeyPathPropertyComponentSyntax.self) == true { return .other }
            guard let access = parent.parent?.as(MemberAccessExprSyntax.self), access.declName.id == parent.id else { return .refers(isType: false) }
            return access.base?.as(DeclReferenceExprSyntax.self).map { Self.plain($0.baseName) } == module ? .refersToGlobal : .other
        default: return .other
        }
    }

    // where what is declared here can be used by its name alone
    private func scope(of start: Syntax, generic: Bool) -> Scope {
        var node: Syntax? = start
        while let at = node {
            switch at.kind {
            case .codeBlockItemList:
                if at.parent?.is(SourceFileSyntax.self) == true { return .everywhere }
                if at.parent?.is(IfConfigClauseSyntax.self) != true { return .node(at.id) }  // `#if` is no scope
            case .functionDecl, .initializerDecl, .subscriptDecl, .closureExpr, .accessorDecl, .forStmt, .ifExpr, .whileStmt, .switchCase, .catchClause, .macroDecl:
                return .node(at.id)
            case .structDecl, .classDecl, .enumDecl, .actorDecl, .protocolDecl, .typeAliasDecl:
                if generic { return .node(at.id) }
            case .memberBlock:
                if let owner = Self.typeName(at.parent) { return .type(owner) }
            default: break
            }
            node = at.parent
        }
        return .everywhere
    }

    static func typeName(_ node: Syntax?) -> String? {
        if let e = node?.as(ExtensionDeclSyntax.self) {
            if let member = e.extendedType.as(MemberTypeSyntax.self) { return plain(member.name) }
            return e.extendedType.as(IdentifierTypeSyntax.self).map { plain($0.name) }
        }
        return node?.asProtocol((any NamedDeclSyntax).self).map { plain($0.name) }
    }

    // MARK: - texts and comments

    struct Text {
        let file: Int
        let at: Int  // of what is between its quotes, UTF-8
        let value: String
        let names: Bool  // the name given in `.part("…")` or `.ghost("…")`
    }

    // the one-line texts without anything put into them
    func texts() -> [Text] {
        files.enumerated().flatMap { i, file in
            file.tree.tokens(viewMode: .sourceAccurate).compactMap { token -> Text? in
                guard case .stringSegment(let value) = token.tokenKind, let literal = token.parent?.parent?.parent?.as(StringLiteralExprSyntax.self),
                      literal.segments.count == 1 else { return nil }
                var names = false
                if let argument = literal.parent?.as(LabeledExprSyntax.self), argument.label == nil, let list = argument.parent?.as(LabeledExprListSyntax.self),
                   list.first == argument, let called = list.parent?.as(FunctionCallExprSyntax.self)?.calledExpression.as(MemberAccessExprSyntax.self) {
                    names = ["part", "ghost"].contains(called.declName.baseName.text)
                }
                return Text(file: i, at: token.positionAfterSkippingLeadingTrivia.utf8Offset, value: value, names: names)
            }
        }
    }

    // the `//` comments of a file, with where they start
    func comments(_ file: Int) -> [(at: Int, text: String)] {
        var found: [(Int, String)] = []
        func read(_ trivia: Trivia, _ start: Int) {
            var at = start
            for piece in trivia.pieces {
                if case .lineComment(let text) = piece { found.append((at, text)) }
                at += piece.sourceLength.utf8Length
            }
        }
        for token in files[file].tree.tokens(viewMode: .sourceAccurate) {
            read(token.leadingTrivia, token.position.utf8Offset)
            read(token.trailingTrivia, token.endPositionBeforeTrailingTrivia.utf8Offset)
        }
        return found
    }
}
