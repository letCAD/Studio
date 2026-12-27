import Foundation

// What a project's program was compiled from, kept beside it: when nothing it's made from changed since, it opens without
// asking the compiler, and when something did, the last program and model are shown while it compiles.
// Any doubt is a compile: files are the same only with the same size and time
public struct CompiledCode: Codable, Sendable {
    private struct File: Codable, Hashable { let path: String; let size: Int; let time: Date }
    private var studio: String?  // the library it runs with
    private let files: Set<File>
    public let texts: [String: String]  // the model's code, with its code2cad.json, as the viewer reads it
    private var program: Date?  // when the compiler wrote it

    public enum State { case same, changed(CompiledCode), unknown }

    // Of the project as it is now, taken before it is compiled. nil when that can't be told from its files
    public init?(_ project: Project) {
        var found: Set<File> = []
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let all = FileManager.default.enumerator(at: project.root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return nil }
        while let file = all.nextObject() as? URL {
            guard let values = try? file.resourceValues(forKeys: keys), values.isSymbolicLink != true else { return nil }  // what is behind a link isn't seen
            if values.isDirectory == true {
                if builtFolders.contains(file.lastPathComponent) { all.skipDescendants() }
                continue
            }
            guard let size = values.fileSize, let time = values.contentModificationDate, found.count < 5000 else { return nil }
            found.insert(File(path: file.path, size: size, time: time))
        }
        files = found
        var texts = project.texts()
        texts["code2cad.json"] = try? String(contentsOf: Config.file(in: project.folder), encoding: .utf8)
        self.texts = texts
    }

    private static func file(_ project: Project) -> URL { project.harness.appendingPathComponent("compiled-\(project.module).json") }

    // when the compiler is done with it, and with the library
    public func keep(for project: Project, code2cad: URL) {
        var done = self
        (done.studio, done.program) = (StudioLibrary(code2cad).name, modified(project.runner))
        guard done.studio != nil, done.program != nil else { return }
        try? JSONEncoder().encode(done).write(to: Self.file(project), options: .atomic)
    }

    // whether the program there is of the project as it is now. unknown: it can't be used, or nobody knows what it is of
    public static func state(of project: Project, code2cad: URL) -> State {
        guard let data = try? Data(contentsOf: file(project)), let last = try? JSONDecoder().decode(CompiledCode.self, from: data),
              let program = modified(project.runner), program == last.program, let studio = last.studio, studio == StudioLibrary(code2cad).name else { return .unknown }
        guard let now = CompiledCode(project), now.files == last.files else { return .changed(last) }
        return .same
    }

    // told to the viewer by `letcad`, when it opens the last program while the code has changed since
    public static let changedFlag = "--changed"
    public static func last(of project: Project) -> CompiledCode? {
        (try? Data(contentsOf: file(project))).flatMap { try? JSONDecoder().decode(CompiledCode.self, from: $0) }
    }
}
