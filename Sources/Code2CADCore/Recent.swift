import Foundation

// projects opened with c2c, most recent first
public enum Recent {
    static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("code2CAD/recent.json")
    }

    public static func list() -> [URL] {
        guard let data = try? Data(contentsOf: file), let paths = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Package.swift").path) }
    }

    public static func add(_ root: URL) {
        let paths = [root.path] + list().map(\.path).filter { $0 != root.path }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Array(paths.prefix(10))).write(to: file, options: .atomic)
    }
}

// the folder with Package.swift that holds this file or folder
public func packageRoot(of path: URL) -> URL? {
    var folder = path.standardizedFileURL
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) else { return nil }
    if !isFolder.boolValue { folder.deleteLastPathComponent() }
    while folder.path != "/" {
        if FileManager.default.fileExists(atPath: folder.appendingPathComponent("Package.swift").path) { return folder }
        folder.deleteLastPathComponent()
    }
    return nil
}
