import StudioCore
import Foundation

// compiles the generated runner; without a log file the output goes to the terminal
// again: after Studio's library was of another Swift
func compile(_ project: Project, code2cad: URL, log: URL? = nil, again: Bool = false) throws -> Bool {
    let code = CompiledCode(project)  // before, as it may change meanwhile
    let problems = try writeHarness(project, code2cad: code2cad)
    if !problems.isEmpty {
        if let log { try problems.joined(separator: "\n").write(to: log, atomically: true, encoding: .utf8) } else { problems.forEach { print($0) } }
        return false
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = StudioLibrary(code2cad).compiling(project.runnerName, of: project)
    if let log {
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let handle = try FileHandle(forWritingTo: log)
        (process.standardOutput, process.standardError) = (handle, handle)
    }
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        guard !again, let log, StudioLibrary(code2cad).isOfAnotherSwift((try? String(contentsOf: log, encoding: .utf8)) ?? "") else { return false }
        return try compile(project, code2cad: code2cad, log: log, again: true)
    }
    code?.keep(for: project, code2cad: code2cad)
    return true
}

// builds what all projects share, so the first one opened doesn't wait for it: `make install` asks
func prepare() -> Never {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = StudioLibrary(code2cad).alone
    guard (try? process.run()) != nil else { exit(1) }
    process.waitUntilExit()
    if process.terminationStatus == 0 { try? fillModules() }  // without it the first project does
    exit(process.terminationStatus)
}

// Compiles a small model, which leaves what Swift keeps of the modules for the projects after it, see StudioLibrary
private func fillModules() throws {
    let files = FileManager.default, root = code2cad.appendingPathComponent(".build/first-project")
    let project = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/first"), module: "first")
    try? files.removeItem(at: root)
    defer { try? files.removeItem(at: root) }
    try files.createDirectory(at: project.sources, withIntermediateDirectories: true)
    try "// swift-tools-version: 6.1\nimport PackageDescription\nlet package = Package(name: \"first\", targets: [.target(name: \"first\")])\n"
        .write(to: root.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    try "import Foundation\nimport LetCAD\nimport Parts\n\nstruct First: Solid {\n    var body: some Solid { Box(20) }\n}\n"
        .write(to: project.sources.appendingPathComponent("First.swift"), atomically: true, encoding: .utf8)
    _ = try compile(project, code2cad: code2cad, log: root.appendingPathComponent("log.txt"))
}

// becomes the runner, which keeps this process and its terminal
// ready: the program that has it already, when it's an example. viewer: the one that shows its prebuilt folder, until it's compiled
func startRunner(_ project: Project, _ arguments: [String], ready: ReadyExamples.Example? = nil, viewer: URL? = nil) -> Never {
    Recent.add(project.folder)
    FileManager.default.changeCurrentDirectoryPath(project.folder.path)
    // the viewer's Open comes back to this command
    if let me = Bundle.main.executablePath { setenv("CODE2CAD_COMMAND", me, 1) }
    setenv("CODE2CAD_SIMULATES", "1", 1)  // an older c2c doesn't know `simulate`, and would show the project again instead
    setenv("CODE2CAD_RENAMES", "1", 1)  // nor `rename`
    setenv("CODE2CAD_ADDS", "1", 1)  // nor `add`
    setenv("CODE2CAD_DELETES", "1", 1)  // nor `delete`
    setenv("CODE2CAD_REFERENCES", "1", 1)  // nor `reference`
    setenv("CODE2CAD_MOVES", "1", 1)  // nor `move`
    setenv("CODE2CAD_COPIES", "1", 1)  // nor `copy`
    setenv("CODE2CAD_OUTLINES", "1", 1)  // nor `outline`
    let program = ready?.program ?? viewer ?? project.runner
    let told = ready?.arguments(for: project, code2cad: code2cad) ?? (viewer == nil ? [] : Prebuilt.arguments(for: project, code2cad: code2cad))
    become(program.path, told + arguments)
    print("FAILED: could not start \(program.path)")
    exit(1)
}

// "/path/Cap.swift:8:24: error: message" becomes "Cap.swift, line 8: message"
func firstError(_ text: String) -> String {
    let text = text.replacing(/\u{1B}\[[0-9;]*m/, with: "").replacing(/\u{1B}\]8;;[^\u{1B}]*\u{1B}\\/, with: "")  // colours and links
    for line in text.split(separator: "\n") {
        guard let found = line.firstMatch(of: /(\w+\.swift):(\d+):\d+:? (?:error: )?(.+)/), line.contains("error") else { continue }
        return "\(found.1), line \(found.2): \(found.3)"
    }
    return text.split(separator: "\n").last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }).map(String.init) ?? "Compiling failed"
}
