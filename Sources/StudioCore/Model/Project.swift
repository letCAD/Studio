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
    // the same model with the numbers in its code asked for, for the instant preview and builds that don't wait for a compile, see LiveCode
    var liveModule: String { "\(module)_Live" }
    public var liveName: String { "code2cad-live-\(module)" }
    public var live: URL { harness.appendingPathComponent(".build/debug/\(liveName)") }

    public init(root: URL, folder: URL, sources: URL, module: String) {
        self.root = root.standardizedFileURL
        self.folder = folder.standardizedFileURL
        self.sources = sources.standardizedFileURL
        self.module = module
    }

    // one model per package: code2cad.json beside Package.swift, the model in the Sources folder that declares its type,
    // or else in the one written as solids
    public init(_ root: URL, model named: String?) throws {
        let model = named ?? "Model"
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
        var problem: (any Error)?
        for folder in folders {
            let found = Project(root: root, folder: root, sources: folder, module: folder.lastPathComponent)
            do {
                if try found.modelRoot() != nil { self = found; return }
            } catch { problem = problem ?? error }
        }
        if let problem { throw ModelProblem(description: "\(problem)") }
        throw ConfigError("No `struct \(model)`, `Assembly` or single `Solid` in \(root.path)/Sources")
    }

    // the model this file or folder is in: the nearest folder with code2cad.json, the target it is in when several are models,
    // or the package's only model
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
        let alone = Result { try Project(root, model: try Config.load(root).model) }
        // reading Package.swift takes a second, and one folder of code can't be several models
        let several = !files.fileExists(atPath: Config.file(in: root).path) && codeFolders(of: root).count > 1
        if several, let target = try PackageInfo.load(root).targets.first(where: { $0.folder == path.standardizedFileURL || isInside(path, $0.folder) }) {
            let asked = Project(root: root, folder: target.folder, sources: target.folder, module: target.name)
            if case .solid = try asked.modelRoot(), try models(in: root).count > 1 { return asked }
        }
        switch alone {
        case .success(let project):
            // the first of several would be a guess
            guard several, try models(in: root).contains(where: { $0.module == project.module }) else { return project }
        case .failure(let problem as ModelProblem): throw ConfigError(problem.description)
        case .failure: break
        }
        let models = try models(in: root)
        if models.isEmpty { return nil }
        throw ConfigError("Several models here, open one: " + models.map { "letcad \($0.folder.path.dropFirst(root.path.count + 1))" }.joined(separator: ", "))
    }

    // every model in the package: targets whose folder has a code2cad.json, and those that are only solids written with
    // letCAD. One of those alone is the package's only model, whose folder is the package's
    public static func models(in root: URL) throws -> [Project] {
        let models = try PackageInfo.load(root).targets.map { Project(root: root, folder: $0.folder, sources: $0.folder, module: $0.name) }
        let marked = { (model: Project) in FileManager.default.fileExists(atPath: Config.file(in: model.folder).path) }
        let found = models.filter { marked($0) || $0.isSolids }
        return found.count > 1 && !FileManager.default.fileExists(atPath: Config.file(in: root).path) ? found : found.filter(marked)
    }

    private static func codeFolders(of root: URL) -> [URL] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return folders.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }

    // a model that can't be told which of its solids to show
    private struct ModelProblem: Error, CustomStringConvertible { let description: String }

    public func modelRoot() throws -> ModelRoot? { try ModelRoot.find(in: texts(), named: try Config.load(folder).model) }

    // written as solids only, without a type that builds them
    var isSolids: Bool { if case .solid = (try? modelRoot()) ?? nil { true } else { false } }

    public func texts() -> [String: String] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)) ?? []
        var texts: [String: String] = [:]
        for file in files where file.pathExtension == "swift" && file.lastPathComponent != "main.swift" {
            texts[file.lastPathComponent] = try? String(contentsOf: file, encoding: .utf8)
        }
        return texts
    }
}
