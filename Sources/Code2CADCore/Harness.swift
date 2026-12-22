import Foundation

// a Swift package whose model code2CAD opens, without the package knowing about code2CAD
public struct Project: Sendable {
    public let root: URL  // the folder with Package.swift
    public let folder: URL  // the model's folder: code2cad.json, out, where the runner works
    public let sources: URL  // the model's Swift files
    public let module: String  // its target in Package.swift
    public var harness: URL { root.appendingPathComponent(".build/code2cad-harness") }
    public var runnerName: String { "code2cad-runner-\(module)" }
    public var runner: URL { harness.appendingPathComponent(".build/debug/\(runnerName)") }
    // the same model with the numbers in its code asked for, only for the instant preview, see LiveCode
    var liveModule: String { "\(module)_Live" }
    public var liveName: String { "code2cad-live-\(module)" }
    public var live: URL { harness.appendingPathComponent(".build/debug/\(liveName)") }

    public init(root: URL, folder: URL, sources: URL, module: String) {
        self.root = root.standardizedFileURL
        self.folder = folder.standardizedFileURL
        self.sources = sources.standardizedFileURL
        self.module = module
    }

    // one model per package: code2cad.json beside Package.swift, the model in the Sources folder that declares its type
    public init(_ root: URL, model: String) throws {
        let files = FileManager.default
        let folders = ((try? files.contentsOfDirectory(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }
        let declares = try Regex("\\bstruct \(model)\\b")
        for folder in folders {
            let swift = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "swift" }
            if swift.contains(where: { (try? String(contentsOf: $0, encoding: .utf8))?.contains(declares) == true }) {
                self.init(root: root, folder: root, sources: folder, module: folder.lastPathComponent)
                return
            }
        }
        throw ConfigError("No `struct \(model)` in \(root.path)/Sources")
    }

    // the model this file or folder is in: the nearest folder with code2cad.json, or the package's only model
    public static func locate(_ path: URL) throws -> Project? {
        guard let root = packageRoot(of: path) else { return nil }
        let files = FileManager.default
        var folder = path.standardizedFileURL
        var isFolder: ObjCBool = false
        if files.fileExists(atPath: folder.path, isDirectory: &isFolder), !isFolder.boolValue { folder.deleteLastPathComponent() }
        while folder.path.count > root.path.count {
            if files.fileExists(atPath: Config.file(in: folder).path) {
                guard let target = try PackageInfo.load(root).target(at: folder) else {
                    throw ConfigError("\(folder.lastPathComponent) has a code2cad.json but no target in Package.swift with path \"\(folder.path.dropFirst(root.path.count + 1))\"")
                }
                return Project(root: root, folder: folder, sources: folder, module: target.name)
            }
            folder.deleteLastPathComponent()
        }
        if let only = try? Project(root, model: try Config.load(root).modelName) { return only }
        let models = try models(in: root)
        if models.isEmpty { return nil }
        throw ConfigError("Several models here, open one: " + models.map { "c2c \($0.folder.path.dropFirst(root.path.count + 1))" }.joined(separator: ", "))
    }

    // every model in the package: targets whose folder has a code2cad.json
    public static func models(in root: URL) throws -> [Project] {
        try PackageInfo.load(root).targets.filter { FileManager.default.fileExists(atPath: Config.file(in: $0.folder).path) }
            .map { Project(root: root, folder: $0.folder, sources: $0.folder, module: $0.name) }
    }

    public func texts() -> [String: String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)) ?? []
        var texts: [String: String] = [:]
        for file in files where file.pathExtension == "swift" && file.lastPathComponent != "main.swift" {
            texts[file.lastPathComponent] = try? String(contentsOf: file, encoding: .utf8)
        }
        return texts
    }
}

// writes the package that compiles the models with the viewer, only the files that changed. Returns what is wrong with this model's marks
public func writeHarness(_ project: Project, code2cad: URL) throws -> [String] {
    let (main, problems) = try runnerMain(project, code2cad: code2cad)
    // every model of the package and the targets they use share one package, so OCCT compiles once
    let others = project.folder == project.root ? [] : try Project.models(in: project.root).filter { $0.module != project.module }
    // a package with one model only needs it to know whether the model uses LetCAD
    let info = project.folder == project.root ? try? PackageInfo.load(project.root) : try PackageInfo.load(project.root)
    let models = [project] + others
    let libraries = project.folder == project.root ? [] : (info?.targets ?? []).filter { t in t.library && !models.contains { $0.module == t.name } }
    var targets: [String] = []
    var links: [(String, URL)] = []
    var problemsFound = problems
    func uses(_ name: String) -> [String] {
        guard let t = info?.targets.first(where: { $0.name == name }) else { return [occt] }
        for p in t.products where p != "OCCTSwift" && !letCAD.contains(p) {
            problemsFound.append("\(name) uses \(p), only OCCTSwift, LetCAD and LetCADParts can come from another package")
        }
        let own = letCAD.filter(t.products.contains).map { ".product(name: \(literal($0)), package: \"letCAD\")" }
        let locals = project.folder == project.root ? [] : t.locals.map(literal)  // a one-model package's other targets aren't compiled
        return locals + (t.products.contains("OCCTSwift") ? [occt] : []) + own
    }
    for library in libraries {
        targets.append("        .target(name: \(literal(library.name)), dependencies: [\(uses(library.name).joined(separator: ", "))], path: \(literal("Sources/" + library.name)), exclude: \(excluded(library.folder))),")
        links.append((library.name, library.folder))
    }
    for model in models {
        targets.append("        .target(name: \(literal(model.module)), dependencies: [\(uses(model.module).joined(separator: ", "))], path: \(literal("Sources/" + model.module)), exclude: \(excluded(model.sources, also: ["main.swift"]))),")
        // a model written with LetCAD gets the instant preview, which needs the library in the runner too
        let previewed = previewBody(model) != nil
        let shapes = previewed ? ", .product(name: \"LetCAD\", package: \"letCAD\")" : ""
        targets.append("        .executableTarget(name: \(literal(model.runnerName)), dependencies: [\(literal(model.module)), .product(name: \"Code2CAD\", package: \(literal(code2cad.lastPathComponent)))\(shapes)], path: \(literal("Sources/" + model.runnerName))),")
        links.append((model.module, model.sources))
        if previewed {
            targets.append("        .target(name: \(literal(model.liveModule)), dependencies: [\(uses(model.module).joined(separator: ", "))], path: \(literal("Sources/" + model.liveModule))),")
            targets.append("        .executableTarget(name: \(literal(model.liveName)), dependencies: [\(literal(model.liveModule)), .product(name: \"Code2CAD\", package: \(literal(code2cad.lastPathComponent)))\(shapes)], path: \(literal("Sources/" + model.liveName))),")
            // the package can't be read without its files; the viewer writes them again before it compiles them
            if !FileManager.default.fileExists(atPath: harness(model, model.liveName).appendingPathComponent("main.swift").path) { _ = try? writeLive(model, code2cad: code2cad) }
        }
    }
    let package = """
    // swift-tools-version: 6.1
    // generated by code2CAD, changes are overwritten
    import PackageDescription

    let package = Package(
        name: "code2cad-harness",
        platforms: [.macOS(.v13)],
        dependencies: [
            .package(path: \(literal(code2cad.path))),
            \(letCADPackage),
            .package(url: "https://github.com/SecondMouseAU/OCCTSwift.git", exact: "4.0.2"),
        ],
        targets: [
    \(targets.joined(separator: "\n"))
        ]
    )

    """
    let files = FileManager.default
    let harness = project.harness
    for (name, folder) in links {
        let link = harness.appendingPathComponent("Sources/\(name)")
        if (try? files.destinationOfSymbolicLink(atPath: link.path)) != folder.path {
            try? files.removeItem(at: link)
            try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.createSymbolicLink(atPath: link.path, withDestinationPath: folder.path)
        }
    }
    for model in models {
        let folder = harness.appendingPathComponent("Sources/\(model.runnerName)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // another model's runner is only compiled by its own viewer, which writes it again first
        let text = model.module == project.module ? main : (try? runnerMain(model, code2cad: code2cad).0) ?? ""
        try update(folder.appendingPathComponent("main.swift"), text)
    }
    try update(harness.appendingPathComponent("Package.swift"), package)
    try pinLetCAD(harness, code2cad: code2cad)
    return problemsFound
}

private func harness(_ project: Project, _ target: String) -> URL { project.harness.appendingPathComponent("Sources/\(target)") }

// What the live program is made from. It answers for any code that differs from it only in numbers, see LiveCode.changes
public struct LiveSource: Sendable {
    public let code: LiveCode
    let main: String  // its sizes and how they're reached

    // another program isn't needed for the other code
    public func covers(_ other: LiveSource) -> Bool { main == other.main && code.changes(to: other.code) != nil }
}

public func liveSource(_ project: Project, code2cad: URL) throws -> LiveSource {
    LiveSource(code: LiveCode(project.texts()), main: try runnerMain(project, code2cad: code2cad, live: true).0)
}

// writes the model's files with their numbers asked for, and the program that runs them. Errors in them and #filePath are
// the real files'. Swift files in folders below are taken as they are
@discardableResult
public func writeLive(_ project: Project, code2cad: URL) throws -> LiveSource {
    let source = try liveSource(project, code2cad: code2cad)
    let files = FileManager.default
    let folder = harness(project, project.liveModule), main = harness(project, project.liveName)
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    try files.createDirectory(at: main, withIntermediateDirectories: true)
    var texts = source.code.asking()
    let base = project.sources.path + "/"
    for case let file as URL in files.enumerator(at: project.sources, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) ?? .init() where file.pathExtension == "swift" {
        let name = String(file.standardizedFileURL.path.dropFirst(base.count))
        if name.contains("/") { texts[name] = try? String(contentsOf: file, encoding: .utf8) }
    }
    var written: Set<String> = ["code2cadNumbers.swift"]
    try update(folder.appendingPathComponent("code2cadNumbers.swift"), LiveCode.answers)
    for (path, text) in texts {
        let name = path.replacingOccurrences(of: "/", with: "+")
        written.insert(name)
        try update(folder.appendingPathComponent(name), "#sourceLocation(file: \(literal(base + path)), line: 1)\n" + text)
    }
    for old in try files.contentsOfDirectory(atPath: folder.path) where !written.contains(old) { try files.removeItem(at: folder.appendingPathComponent(old)) }
    try update(main.appendingPathComponent("main.swift"), source.main)
    return source
}

private let occt = ".product(name: \"OCCTSwift\", package: \"OCCTSwift\")"

// the libraries a model can use from the letCAD package
private let letCAD = ["LetCAD", "LetCADParts"]

// the letCAD package as code2CAD's own Package.swift asks for it: SwiftPM wants both to ask for the same
private var letCADPackage: String {
    ProcessInfo.processInfo.environment["LETCAD_HOME"].map { ".package(name: \"letCAD\", path: \(literal($0)))" }
        ?? ".package(url: \"https://github.com/letCAD/letCAD.git\", branch: \"main\")"
}

// Models compile with the letCAD commit code2CAD was tested with, the one in its Package.resolved, not the newest one
// the first time and that one ever after. The harness has the same two packages, so it can take the whole file.
private func pinLetCAD(_ harness: URL, code2cad: URL) throws {
    guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil else { return }
    let wanted = code2cad.appendingPathComponent("Package.resolved"), pins = harness.appendingPathComponent("Package.resolved")
    guard let revision = letCADRevision(wanted), letCADRevision(pins) != revision else { return }
    try update(pins, String(contentsOf: wanted, encoding: .utf8))
}

private func letCADRevision(_ resolved: URL) -> String? {
    struct File: Decodable {
        struct Pin: Decodable {
            struct State: Decodable { let revision: String? }
            let identity: String
            let state: State
        }
        let pins: [Pin]
    }
    let file = try? JSONDecoder().decode(File.self, from: Data(contentsOf: resolved))
    return file?.pins.first { $0.identity == "letcad" }?.state.revision
}

// what in a target's folder isn't Swift: notes, config, reference files, output
private func excluded(_ folder: URL, also: [String] = []) -> String {
    let files = FileManager.default
    let entries = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { entry in
        var isFolder: ObjCBool = false
        files.fileExists(atPath: entry.path, isDirectory: &isFolder)
        if !isFolder.boolValue { return entry.pathExtension != "swift" }
        let inside = files.enumerator(at: entry, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return !inside.contains { $0.pathExtension == "swift" }
    }
    let names = Set(entries.map(\.lastPathComponent) + also.filter { files.fileExists(atPath: folder.appendingPathComponent($0).path) })
    return "[" + names.sorted().map(literal).joined(separator: ", ") + "]"
}

// the runner's main.swift for one model, and what is wrong with its marks
private func runnerMain(_ project: Project, code2cad: URL, live: Bool = false) throws -> (String, [String]) {
    let config = try Config.load(project.folder)
    let model = config.modelName
    let scan = scanSizes(project.texts())
    var problems = scan.problems
    var sizes: [String] = []
    for mark in ordered(scan.marks, groups: config.groups) {
        guard let path = scan.path(to: mark.owner, from: model) else {
            problems.append("\(mark.file): \(mark.owner) is not a `var x = \(mark.owner)()` in \(model), so \(mark.field) can't be changed")
            continue
        }
        let keyPath = "\\.\((path + [mark.field]).joined(separator: "."))"
        let kind = mark.toggle ? "toggle(\(literal(mark.key)), \(literal(mark.group)), \(literal(mark.label)), \(keyPath))"
            : mark.choices.map { list in "choice(\(literal(mark.key)), \(literal(mark.group)), \(literal(mark.label)), [\(list.map { "\($0)" }.joined(separator: ", "))], \(keyPath))" }
            ?? "size(\(literal(mark.key)), \(literal(mark.group)), \(literal(mark.label)), (\(mark.min))...(\(mark.max)), \(keyPath))"
        sizes.append("            .\(kind)\(mark.advanced ? ".advanced()" : ""),")
    }
    let axes = (config.anchors ?? [:]).sorted { $0.key < $1.key }
    // a model whose build takes `only:` builds just the parts asked for, the others are left out after a whole build
    let focusable = project.texts().values.contains { $0.contains(/func build\(draft: Bool, only: Set<String>\?/) }
    if let wrong = axes.first(where: { !["x", "y", "z"].contains($0.key) }) { problems.append("code2cad.json: anchors are by axis x, y or z, not \(wrong.key)") }
    let anchors = config.anchors == nil ? "nil" : "[" + axes.map { "\(literal($0.key)): [" + $0.value.map { "self.\($0)" }.joined(separator: ", ") + "]" }.joined(separator: ", ") + (axes.isEmpty ? ":]" : "]")
    let body = previewBody(project)
    let colors = scan.colors.filter { $0.isProperty(of: $0.owner) }.map { "\(literal($0.owner)): 0x\($0.value.dropFirst())" }
    let written = colors.isEmpty ? ":" : colors.joined(separator: ", ")
    let preview = body.map { body in
        "\n\n    public func preview(only: Set<String>?) -> String? { \(body).previewJSON() }"
            + "\n\n    public func pick(_ request: String, only: Set<String>?) -> String? { LetCAD.Picking.answer(request) { \(body) } }"
            + "\n\n    public func paints(only: Set<String>?) -> [String: Code2CAD.PartPaint] {"
            + "\n        Code2CAD.PartPaint.byPart(\(body).partColors().map { ($0.name, .init(rgb: $0.rgb, owner: $0.owner, file: $0.at?.file, line: $0.at?.line, column: $0.at?.column)) }, written: [\(written)])"
            + "\n    }"
    } ?? ""
    let main = """
    // generated by code2CAD from the project's code2cad: comments and code2cad.json, changes are overwritten
    import Code2CAD\(body == nil ? "" : "\nimport LetCAD")
    @testable import \(live ? project.liveModule : project.module)

    extension \(model): Code2CAD.Design {
        public static var parameters: [Code2CAD.Parameter<\(model)>] {
            [
    \(sizes.joined(separator: "\n"))
            ]
        }

        public func assemble(draft: Bool, only: Set<String>?) throws -> Code2CAD.Assembly {
            let a = try \(focusable ? "build(draft: draft, only: only)" : "build(draft: draft)")
            return Code2CAD.Assembly(
                parts: a.parts.map { ($0.0, $0.1) }, references: a.references.map { ($0.0, $0.1) },
                clashes: a.clashes.map { ($0.0, $0.1, $0.2) }, notes: a.notes, info: a.info, anchors: \(anchors))
        }\(preview)
    }

    Code2CAD.run(\(model).self, project: \(literal(project.root.path)), folder: \(literal(project.folder.path)), sources: \(literal(project.sources.path)), module: \(literal(project.module)), code2cad: \(literal(code2cad.path))\(live ? ", numbers: .init(tell: { (code2cadNumbers, code2cadMissed) = ($0, false) }, missed: { code2cadMissed })" : ""))

    """
    return (main, problems)
}

// an unchanged file keeps its date, so nothing recompiles
private func update(_ file: URL, _ text: String) throws {
    if (try? String(contentsOf: file, encoding: .utf8)) == text { return }
    try text.write(to: file, atomically: true, encoding: .utf8)
}

private func literal(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

// How the runner reaches the model's LetCAD tree for the instant preview: `body` or `body()`, or nil when
// the model isn't written with LetCAD. A `var body: some Solid`, or a `func body` whose arguments all have
// defaults, in the model's own struct or an extension of it.
public func previewBody(_ project: Project) -> String? {
    let model = (try? Config.load(project.folder))?.modelName ?? "Model"
    guard let target = (try? PackageInfo.load(project.root))?.targets.first(where: { $0.name == project.module }),
          letCAD.contains(where: target.products.contains) else { return nil }
    return previewBody(in: project.texts(), model: model)
}

public func previewBody(in texts: [String: String], model: String) -> String? {
    guard let declaration = try? Regex("\\b(struct|extension)\\s+\(NSRegularExpression.escapedPattern(for: model))\\b[^{]*\\{") else { return nil }
    for name in texts.keys.sorted() {
        let text = withoutCommentsAndStrings(texts[name]!)
        for match in text.matches(of: declaration) {
            let outer = topLevel(of: text[match.range.upperBound...])
            if text[match.range].contains(/:[^{]*\bSolid\b/) || outer.contains(/\bvar\s+body\s*:\s*some\s+(LetCAD\s*\.\s*)?Solid\b/) { return "body" }
            for found in outer.matches(of: /\bfunc\s+body\s*\(([^)]*)\)\s*->\s*some\s+(LetCAD\s*\.\s*)?Solid\b/) {
                let arguments = found.output.1.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                // a body that takes `only:` describes just the focused parts, as the build makes just them
                if arguments.allSatisfy({ $0.contains("=") }) { return arguments.contains { $0.hasPrefix("only:") || $0.hasPrefix("only ") } ? "body(only: only)" : "body()" }
            }
        }
    }
    return nil
}

// the code inside the braces that start just before, without what nested braces hold
private func topLevel(of text: Substring) -> String {
    var depth = 1
    var out = ""
    for c in text {
        if c == "{" { depth += 1 } else if c == "}" { depth -= 1; if depth == 0 { break } } else if depth == 1 { out.append(c) }
    }
    return out
}

// comments and the insides of string literals blanked, so their braces and words don't count
private func withoutCommentsAndStrings(_ text: String) -> String {
    var out = ""
    var chars = Array(text)[...]
    while let c = chars.first {
        if c == "/", chars.dropFirst().first == "/" {
            while let d = chars.first, d != "\n" { chars = chars.dropFirst() }
        } else if c == "/", chars.dropFirst().first == "*" {
            chars = chars.dropFirst(2)
            while !chars.isEmpty, !(chars.first == "*" && chars.dropFirst().first == "/") { chars = chars.dropFirst() }
            chars = chars.dropFirst(2)
            out.append(" ")
        } else if c == "\"" {
            chars = chars.dropFirst()
            while let d = chars.first, d != "\"", d != "\n" { chars = chars.dropFirst(d == "\\" ? 2 : 1) }
            chars = chars.dropFirst()
            out.append("\"\"")
        } else {
            out.append(c)
            chars = chars.dropFirst()
        }
    }
    return out
}
