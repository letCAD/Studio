import Code2CADCore
import Foundation

let usage = """
    c2c [view] [project] [port] [--no-open]   shows the project in the browser, the current folder by default
    c2c build [project] [folder] [--params file] [--draft]   writes STL and STEP files to folder, project/out by default
    """

// the code2CAD package, compiled with each project: where this was built from, or CODE2CAD_HOME
let code2cad = ProcessInfo.processInfo.environment["CODE2CAD_HOME"].map { URL(fileURLWithPath: $0) }
    ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let absolute = { (path: String) in URL(fileURLWithPath: path, relativeTo: here).standardizedFileURL.path }
let isFolder = { (path: String) in
    var folder: ObjCBool = false
    return FileManager.default.fileExists(atPath: absolute(path), isDirectory: &folder) && folder.boolValue
}

var arguments = Array(CommandLine.arguments.dropFirst())
if ["help", "-h", "--help"].contains(arguments.first) {
    print(usage)
    exit(0)
}
let command = ["view", "build"].contains(arguments.first) ? arguments.removeFirst() : "view"
let root = URL(fileURLWithPath: absolute(arguments.first.flatMap { isFolder($0) ? $0 : nil } ?? "."))
if let first = arguments.first, isFolder(first) { arguments.removeFirst() }
guard FileManager.default.fileExists(atPath: code2cad.appendingPathComponent("Package.swift").path) else {
    print("FAILED: code2CAD's files are not in \(code2cad.path), set CODE2CAD_HOME to the code2CAD folder")
    exit(1)
}

do {
    let project = try Project(root, model: try Config.load(root).modelName)
    let problems = try writeHarness(project, code2cad: code2cad)
    if !problems.isEmpty {
        problems.forEach { print($0) }
        exit(1)
    }
    print("Compiling \(project.module)… (a minute or two the first time)")
    let compile = Process()
    compile.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    compile.arguments = ["swift", "build", "--package-path", project.harness.path]
    try compile.run()
    compile.waitUntilExit()
    guard compile.terminationStatus == 0 else { exit(1) }

    // the runner works in the project folder, so paths given here are made absolute first
    var rest = [command]
    if command == "build" {
        let folder = arguments.first.flatMap { $0.hasPrefix("--") ? nil : $0 }
        rest.append(folder.map(absolute) ?? project.root.appendingPathComponent("out").path)
        var flags = Array(arguments.dropFirst(folder == nil ? 0 : 1))
        if let i = flags.firstIndex(of: "--params"), i + 1 < flags.count { flags[i + 1] = absolute(flags[i + 1]) }
        rest += flags
    } else {
        rest += arguments
    }
    FileManager.default.changeCurrentDirectoryPath(project.root.path)
    let argv = ([project.runner.path] + rest).map { strdup($0) } + [nil]
    execv(project.runner.path, argv)
    print("FAILED: could not start \(project.runner.path)")
    exit(1)
} catch {
    print("FAILED: \(error)")
    exit(1)
}
