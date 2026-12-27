import Foundation

// The examples, already compiled and built, so the first one opens at once instead of after a compile: one program
// that has them all, and so OpenCascade once, with the code each was made from, its shapes, what each number changes and a picture. GitHub makes it
// for each version of main, or `make publish-examples` on a computer, `letcad` downloads the one for the version it is, and anything it can't answer for is
// compiled as any project is. Nothing depends on it being there
public enum ReadyExamples {
    public static let program = "studio-examples"
    public static let live = "_Live"  // after the module's name: the same with the numbers in its code asked for, see LiveCode

    // one of them
    public struct Example: Sendable {
        public let program: URL
        public let original: Project  // the code it was made from
        public var shapes: URL { original.root.appendingPathComponent("shapes") }  // as a viewer's build, without STEP files
        public var changes: URL { original.root.appendingPathComponent("changes") }  // what each size and constant changes
        public var picture: URL { original.root.appendingPathComponent("picture.png") }

        // before what any runner is told
        public func arguments(for project: Project, code2cad: URL, live: Bool = false) -> [String] {
            [original.module + (live ? ReadyExamples.live : ""), project.root.path, code2cad.path]
        }

        init?(_ project: Project, in folder: URL) {
            let root = folder.appendingPathComponent(project.module)
            program = folder.appendingPathComponent(ReadyExamples.program)
            original = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/\(project.module)"), module: project.module)
            let files = FileManager.default
            guard project.folder == project.root, project.sources.path == project.root.appendingPathComponent("Sources/\(project.module)").path,
                  files.isExecutableFile(atPath: program.path), files.fileExists(atPath: original.sources.path) else { return nil }
        }

        // the project is this example, with other numbers at most. What it can't be told is compiled by the viewer
        func answers(for project: Project) -> Bool { LiveCode(original.texts()).changes(to: LiveCode(project.texts())) != nil }
        func isUnchanged(in project: Project) -> Bool { original.texts() == project.texts() }
    }

    // every version's own, beside the list of recent projects
    static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("code2CAD/examples") }

    // for this project, when it is one of the examples and there is a program for this version of Studio
    public static func example(for project: Project, code2cad: URL) -> Example? {
        // asked last, as it runs git
        guard let versions = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil),
              versions.contains(where: { Example(project, in: $0) != nil }), let version = version(of: code2cad),
              let found = Example(project, in: folder.appendingPathComponent(version)), found.answers(for: project) else { return nil }
        return found
    }

    // in that program, which is in the version's folder
    public static func running(_ project: Project) -> Example? {
        Bundle.main.executableURL.flatMap { Example(project, in: $0.resolvingSymlinksInPath().deletingLastPathComponent()) }
    }

    // for the lists of projects, where the version before does too
    public static func picture(of project: Project) -> URL? {
        let versions = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return versions.lazy.compactMap { Example(project, in: $0) }.first { $0.isUnchanged(in: project) && FileManager.default.fileExists(atPath: $0.picture.path) }?.picture
    }

    // What it is made from, as git names it: the code of Studio, letCAD and the examples. nil when Studio's own code was
    // changed here, or letCAD is a checkout, as another program then has to be compiled
    public static func version(of code2cad: URL) -> String? {
        guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil,
              git(["status", "--porcelain", "--", "Sources", "Package.swift", "Package.resolved"], in: code2cad) == "",
              let names = git(["rev-parse", "HEAD:Sources", "HEAD:Package.resolved", "HEAD:Examples"], in: code2cad)?.split(separator: "\n"), names.count == 3 else { return nil }
        return names.map { $0.prefix(10) }.joined(separator: "-")
    }

    private static func git(_ arguments: [String], in folder: URL) -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "-C", folder.path] + arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    // MARK: - the download

    // its name among the files of the release called "examples"
    public static func archive(_ version: String) -> String {
        #if os(Linux)
        let system = "linux"
        #else
        let system = "macos"
        #endif
        #if arch(arm64)
        return "\(version)-\(system)-arm64.tar.xz"
        #else
        return "\(version)-\(system)-x86_64.tar.xz"
        #endif
    }

    private static let repository = "letCAD/Studio"
    // STUDIO_EXAMPLES has them elsewhere, for tests. While the repository is private, `gh` gets them for somebody signed in with access to it
    private static func download(_ name: String, to file: URL) -> Bool {
        let elsewhere = ProcessInfo.processInfo.environment["STUDIO_EXAMPLES"]
        let address = elsewhere ?? "https://github.com/\(repository)/releases/download/examples"
        return run("curl", ["-fsSL", "--retry", "2", "--connect-timeout", "15", "-o", file.path, "\(address)/\(name)"])
            || (elsewhere == nil && run("gh", ["release", "download", "examples", "--repo", repository, "--pattern", name, "--output", file.path, "--clobber"]))
    }

    public enum Fetched { case here, downloaded, none }

    // Downloads it for this version, unless it is here. It is put in place when it is whole, and those of versions before
    // the last are removed. There is none for a few minutes after a change of Studio, nor for a changed Studio
    @discardableResult
    public static func fetch(code2cad: URL) -> Fetched {
        let files = FileManager.default
        guard let version = version(of: code2cad) else { return .none }
        let place = folder.appendingPathComponent(version)
        if files.fileExists(atPath: place.path) { return .here }
        let part = folder.appendingPathComponent(".\(version)-\(ProcessInfo.processInfo.processIdentifier)"), archive = part.appendingPathExtension("tar.xz")
        defer { for file in [part, archive] { try? files.removeItem(at: file) } }
        guard (try? files.createDirectory(at: part, withIntermediateDirectories: true)) != nil,
              download(self.archive(version), to: archive),
              run("tar", ["-xf", archive.path, "-C", part.path]), run(part.appendingPathComponent(program).path, [], expecting: 2),  // it says how it's used, so it runs on this computer
              (try? files.moveItem(at: part, to: place)) != nil else { return .none }
        let others = ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { $0.lastPathComponent != version }.sorted { modified($0) ?? .distantPast > modified($1) ?? .distantPast }
        for old in others.dropFirst() { try? files.removeItem(at: old) }  // a viewer may still run the last one
        return .downloaded
    }

    private static func run(_ program: String, _ arguments: [String], expecting status: Int32 = 0) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = [program] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationReason == .exit && process.terminationStatus == status
    }
}
