import Foundation

// A model's `prebuilt` folder: its shapes, small enough to be kept in git, so that who opens the project for the first
// time sees the model while its code compiles. It has no program, so it's good for any computer and any version of Studio.
// `letcad build --prebuilt` makes it, and a build after that brings it up to date. It is only something to look at
public enum Prebuilt {
    public static let name = "prebuilt"
    public static let flag = "--prebuilt"

    // nobody reads what changed in them, so a pull request doesn't list it
    private static let attributes = "* -diff linguist-generated\n"

    public static func folder(of project: Project) -> URL { project.folder.appendingPathComponent(name) }
    public static func exists(for project: Project) -> Bool {
        FileManager.default.fileExists(atPath: folder(of: project).appendingPathComponent("report.json").path)
    }

    // The program that shows it, nil without a prebuilt folder or when Studio's library has to be compiled first
    public static func viewer(for project: Project, code2cad: URL) -> URL? { exists(for: project) ? StudioLibrary(code2cad).viewer : nil }

    // before what any runner is told
    public static func arguments(for project: Project, code2cad: URL) -> [String] {
        [project.root.path, project.folder.path, project.sources.path, project.module, code2cad.path]
    }

    // The files of a build that are shown, and its report. A file that is the same isn't written, so git sees only the
    // parts that changed. The report is last, as in any build
    public static func write(_ files: [String], report: Data, from build: URL, to folder: URL) throws {
        let manager = FileManager.default, last = folder.appendingPathComponent("report.json"), git = folder.appendingPathComponent(".gitattributes")
        let wanted = Set(files)
        for old in (try? manager.subpathsOfDirectory(atPath: folder.path)) ?? [] where !wanted.contains(old) && ![last, git].map(\.lastPathComponent).contains(old) {
            var isFolder: ObjCBool = false
            let file = folder.appendingPathComponent(old)
            if manager.fileExists(atPath: file.path, isDirectory: &isFolder), !isFolder.boolValue { try manager.removeItem(at: file) }
        }
        for file in wanted {
            let to = folder.appendingPathComponent(file), new = try Data(contentsOf: build.appendingPathComponent(file))
            if (try? Data(contentsOf: to)) == new { continue }
            try manager.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try new.write(to: to, options: .atomic)
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        if !manager.fileExists(atPath: git.path) { try attributes.write(to: git, atomically: true, encoding: .utf8) }
        if (try? Data(contentsOf: last)) != report { try report.write(to: last, options: .atomic) }
    }
}

// what `letcad` writes in a model's folder, which isn't the model
public let builtFolders: Set<String> = ["out", Prebuilt.name]
