import StudioCore
import Foundation

// The code a language model suggests, built to look at before any of it is in the project. It's put in a copy of the
// package, in the viewer's own folder, and compiled and built there as soon as the answer is whole. So it runs before
// anyone has read it: AskAnswer.refusals was asked first, and isn't a sandbox. All of it is used on the server's queue
final class AskPreview: @unchecked Sendable {
    struct Page: Encodable {
        struct Part: Encodable { let name, file: String; let edges: String?; let color: Int; let ghost: Bool }
        let state: String  // building, shown or failed
        var base: String?  // where the parts' files are
        var parts: [Part] = []
        var problems: [String] = []  // what the build found, or why there is none
    }

    private let queue: DispatchQueue, folder: URL, code2cad: URL
    private var turn = 0
    private var process: Process?
    private var working = false
    private var result: Page?

    init(_ queue: DispatchQueue, in folder: URL, code2cad: URL) { (self.queue, self.folder, self.code2cad) = (queue, folder, code2cad) }

    var page: Page? { result ?? (working ? Page(state: "building") : nil) }

    func show(_ project: Project, _ edits: [FileEdit]) {
        clear()
        working = true
        let mine = turn, copy = folder.appendingPathComponent("ask-project"), code2cad = code2cad
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let made = Result { () throws -> Project in
                let project = try Self.copy(project, to: copy)
                try apply(edits, in: project.root)
                if let first = try writeHarness(project, code2cad: code2cad).first { throw ConfigError(first) }
                return project
            }
            queue.async { [self] in
                guard mine == turn else { return }
                switch made {
                case .failure(let error): fail("\(error)")
                case .success(let project): compile(project)
                }
            }
        }
    }

    // again: after the library was of another Swift
    private func compile(_ project: Project, again: Bool = false) {
        let library = StudioLibrary(code2cad)
        start("/bin/sh", library.compiling(project.runnerName, of: project), in: project.root, log: "compile") { [self] ended, text in
            if !ended, !again, library.isOfAnotherSwift(text) { return compile(project, again: true) }
            guard ended else { return fail(text.split(separator: "\n").first { $0.contains("error: ") }.map(String.init) ?? "It could not be compiled") }
            build(project)
        }
    }

    func clear() {
        turn += 1
        process?.terminate()
        (process, working, result) = (nil, false, nil)
    }

    private func fail(_ problem: String) { result = Page(state: "failed", problems: [problem]) }

    private func build(_ project: Project) {
        let name = "ask-\(turn)-\(Int(Date().timeIntervalSince1970))", out = folder.appendingPathComponent(name)
        do { try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true) } catch { return fail("\(error)") }
        start(project.runner.path, ["build", out.path, "--quick"], in: project.folder, log: "build") { [self] _, text in
            guard let report = try? JSONDecoder().decode(Report.self, from: Data(contentsOf: out.appendingPathComponent("report.json"))) else {
                return fail(text.split(separator: "\n").last { $0.hasPrefix("FAILED: ") }.map { String($0.dropFirst(8)) } ?? "The build crashed")
            }
            result = Self.page(report, base: "/preview/\(name)/", marks: scanSizes(project.texts()).colors)
        }
    }

    // in the colours the viewer will paint them in
    private static func page(_ report: Report, base: String, marks: [ColorMark]) -> Page {
        let ghosts = Set(report.references.map(\.name)), hidden = Set(report.layers.filter { !$0.visible }.map(\.label)), colors = report.partColors(marks)
        let parts = (report.parts + report.references).filter { !hidden.contains($0.layer) }.map {
            Page.Part(name: $0.name, file: $0.file, edges: $0.edges, color: colors[$0.name] ?? 0x999999, ghost: ghosts.contains($0.name))
        }
        return Page(state: "shown", base: base, parts: parts, problems: report.problems + report.notes)
    }

    // done: whether it ended well, and what it said. Not called for one that was stopped
    private func start(_ program: String, _ arguments: [String], in place: URL, log name: String, _ done: @escaping @Sendable (Bool, String) -> Void) {
        let mine = turn, process = Process(), log = folder.appendingPathComponent("ask-\(name).txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try? FileHandle(forWritingTo: log)
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.currentDirectoryURL = place
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { [self] ended in
            let well = ended.terminationStatus == 0
            queue.async { [self] in
                guard mine == turn else { return }
                self.process = nil
                done(well, (try? String(contentsOf: log, encoding: .utf8)) ?? "")
            }
        }
        do {
            try process.run()
            self.process = process
        } catch { fail("\(error)") }
    }

    // The package beside its own .build, which stays from one answer to the next so that the next compiles faster
    static func copy(_ project: Project, to copy: URL) throws -> Project {
        let files = FileManager.default, left: Set<String> = [".build", ".git", ".swiftpm", "out"]
        try files.createDirectory(at: copy, withIntermediateDirectories: true)
        for old in try files.contentsOfDirectory(atPath: copy.path) where old != ".build" { try files.removeItem(at: copy.appendingPathComponent(old)) }
        for name in try files.contentsOfDirectory(atPath: project.root.path) where !left.contains(name) {
            try files.copyItem(at: project.root.appendingPathComponent(name), to: copy.appendingPathComponent(name))
        }
        func there(_ url: URL) -> URL { copy.appendingPathComponent(String(url.path.dropFirst(project.root.path.count))) }
        return Project(root: copy, folder: there(project.folder), sources: there(project.sources), module: project.module)
    }
}
