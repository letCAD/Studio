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
        let files = FileManager.default
        let skip: Set<String> = ["build", "out", "node_modules", "reference", "vendor"]
        let entries = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? [])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let isFolder = { (url: URL) in (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        let root = packageRoot(of: folder)
        let withModels = root.map { r in packages[r.path] ?? { let has = !((try? Project.models(in: r)) ?? []).isEmpty || isModel(r); packages[r.path] = has; return has }() } ?? false
        let code = withModels ? entries.filter { !isFolder($0) && treeFiles.contains($0.pathExtension) }.map(\.lastPathComponent) : []
        let children = depth == 0 ? [] : entries.filter { isFolder($0) && !skip.contains($0.lastPathComponent) }.compactMap { walk($0, depth - 1) }
        let model = isModel(folder)
        guard model || !code.isEmpty || !children.isEmpty else { return nil }
        return Folder(name: folder.lastPathComponent, path: folder.path, model: model, files: code, children: children)
    }
    return walk(top.standardizedFileURL, depth)
}

// a folder with its own code2cad.json and target, or a package with one model
public func isModel(_ folder: URL) -> Bool {
    let files = FileManager.default
    let hasConfig = files.fileExists(atPath: Config.file(in: folder).path)
    let isPackage = files.fileExists(atPath: folder.appendingPathComponent("Package.swift").path)
    guard hasConfig || isPackage, let found = try? Project.locate(folder) else { return false }
    return found.folder.standardizedFileURL.path == folder.standardizedFileURL.path
}

// the models in the tree, top to bottom
public func models(in tree: Folder) -> [Folder] {
    (tree.model ? [tree] : []) + tree.children.flatMap { models(in: $0) }
}
