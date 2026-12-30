import Foundation

// a folder of the viewer's file tree
public struct Folder: Codable, Sendable {
    public let name: String
    public let path: String
    public let model: Bool  // opens as a model
    public let files: [String]  // the code in it, by name
    public let children: [Folder]
}

// file kinds the tree shows and the viewer serves
public let treeFiles: Set<String> = ["swift", "json", "md"]

// the code of the packages with models under top, and the folders on the way; nil when there are none
public func modelTree(_ top: URL, depth: Int = 6) -> Folder? {
    var packages: [String: Bool] = [:]  // package root: has models
    func walk(_ folder: URL, _ depth: Int) -> Folder? {
        let folder = folder.standardizedFileURL  // the Mac lists what is in /tmp and /var as in /private, other paths don't say it
        let files = FileManager.default
        let skip: Set<String> = builtFolders.union(["build", "node_modules", "reference", "vendor"])
        let entries = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let isFolder = { (url: URL) in (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        let root = packageRoot(of: folder)
        let withModels = root.map { r in packages[r.path] ?? { let has = isModel(r) || !((try? Project.models(in: r)) ?? []).isEmpty; packages[r.path] = has; return has }() } ?? false
        let code = withModels ? entries.filter { !isFolder($0) && treeFiles.contains($0.pathExtension) }.map(\.lastPathComponent) : []
        let children = depth == 0 ? [] : entries.filter { isFolder($0) && !skip.contains($0.lastPathComponent) }.compactMap { walk($0, depth - 1) }
        let model = isModel(folder)
        guard model || !code.isEmpty || !children.isEmpty else { return nil }
        return Folder(name: folder.lastPathComponent, path: folder.path, model: model, files: code, children: children)
    }
    return walk(top.standardizedFileURL, depth)
}

// a target's folder that is a model, see Project.models, or a package with one model
public func isModel(_ folder: URL) -> Bool {
    let files = FileManager.default
    let hasConfig = files.fileExists(atPath: Config.file(in: folder).path)
    let isPackage = files.fileExists(atPath: folder.appendingPathComponent("Package.swift").path)
    let hasCode = { ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).contains { $0.hasSuffix(".swift") } }
    guard hasConfig || isPackage || hasCode(), let found = try? Project.locate(folder) else { return false }
    return found.folder.standardizedFileURL.path == folder.standardizedFileURL.path
}

// what opening a folder or file shows: the model it is or is in, else the one of those below it that was used last.
// top: where the tree starts then, nil for the model's package. Nothing when there is no model
public func modelToOpen(_ given: URL, recent: [URL] = Recent.list()) throws -> (project: Project, top: URL?)? {
    let given = given.standardizedFileURL
    if !isModel(given), (try? Project.locate(given)) == nil, let tree = modelTree(given) {
        let paths = models(in: tree).map(\.path)
        if let path = recent.map(\.standardizedFileURL.path).first(where: { paths.contains($0) }) ?? paths.first {
            return try Project.locate(URL(fileURLWithPath: path)).map { ($0, given) }
        }
    }
    return try Project.locate(given).map { ($0, nil) }
}

// whether a file or folder is somewhere in the folder
public func isInside(_ path: URL, _ folder: URL) -> Bool {
    path.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/")
}

// the models in the tree, top to bottom
public func models(in tree: Folder) -> [Folder] {
    (tree.model ? [tree] : []) + tree.children.flatMap { models(in: $0) }
}
