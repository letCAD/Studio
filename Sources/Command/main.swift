import StudioCore
import Foundation
import Thumbnails

let usage = """
    letcad [view] [project] [port] [--no-open]   shows the project in the browser; outside a project, a page to choose one, or start a new one
    letcad build [project] [folder] [--params file] [--draft] [--prebuilt]   writes 3MF, STL and STEP files to folder, project/out by default.
        --prebuilt also keeps its shapes in project/prebuilt, to commit: the model is there at once when somebody opens it first
    A project is a folder or file inside a Swift package with a Model struct. A package can hold several:
    each in its own target folder, sharing the package's other targets. One that isn't only solids needs a code2cad.json there.
    """

// the code2CAD package, compiled with each project: where this was built from, or CODE2CAD_HOME
let code2cad = ProcessInfo.processInfo.environment["CODE2CAD_HOME"].map { URL(fileURLWithPath: $0) }
    ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
let here = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let absolute = { (path: String) in URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: here).standardizedFileURL }
let exists = { (path: String) in FileManager.default.fileExists(atPath: absolute(path).path) }

var arguments = Array(CommandLine.arguments.dropFirst())
if ["help", "-h", "--help"].contains(arguments.first) {
    print(usage)
    exit(0)
}
// a test of a part, started by the viewer's server: here and not there, because this program is compiled for speed
if arguments.first == "simulate", let folder = arguments.dropFirst().first { simulate(absolute(folder)) }
// a part's new name, asked by the server too: only this program has the Swift parser
if arguments == ["prepare"] { prepare() }
if arguments == ["fetch-examples"] { fetchExamples() }
if arguments.count == 2, arguments[0] == "make-examples" {
    do { try makeExamples(absolute(arguments[1])) } catch { print("FAILED: \(error)"); exit(1) }
}
// the picture of an example for the start page, from a build of it: `make example-pictures`
if arguments.count == 4, arguments[0] == "picture" {
    do {
        guard let project = try Project.locate(absolute(arguments[1])), let picture = Thumbnail.png(of: project, builtIn: absolute(arguments[2])) else { throw ConfigError("No picture of \(arguments[1])") }
        try picture.write(to: absolute(arguments[3]))
        exit(0)
    } catch { print("FAILED: \(error)"); exit(1) }
}
if arguments == ["rename"] { rename() }
if arguments == ["add"] { add() }
if arguments == ["delete"] { delete() }
if arguments == ["reference"] { reference() }
if arguments == ["move"] { move() }
if arguments == ["copy"] { copy() }
if arguments == ["outline"] { outline() }
let command = ["view", "build"].contains(arguments.first) ? arguments.removeFirst() : "view"
// the viewer's Open: the start page, with the models of the package it came from
var from: URL?
if let i = arguments.firstIndex(of: "--from"), i + 1 < arguments.count {
    from = URL(fileURLWithPath: arguments[i + 1])
    arguments.removeSubrange(i...i + 1)
}
var first: String?  // the model to open straight away
if let i = arguments.firstIndex(of: "--open"), i + 1 < arguments.count {
    first = arguments[i + 1]
    arguments.removeSubrange(i...i + 1)
}
let choose = arguments.contains("--choose")
arguments.removeAll { $0 == "--choose" }
let given = arguments.first.flatMap { !$0.hasPrefix("--") && exists($0) && Int($0) == nil ? $0 : nil }
if given != nil { arguments.removeFirst() }
guard FileManager.default.fileExists(atPath: code2cad.appendingPathComponent("Package.swift").path) else {
    print("FAILED: code2CAD's files are not in \(code2cad.path), set CODE2CAD_HOME to the code2CAD folder")
    exit(1)
}

do {
    // a folder given must be a project, the current folder may be anything
    let target = given.map(absolute) ?? here
    var project: Project?
    do {
        project = choose ? nil : try Project.locate(target)
    } catch where command == "view" && modelTree(target) != nil {
        first = target.path  // several models here: the start page shows them as a tree
    }
    // no model in or above, but some below, like `c2c .` in the folder that holds the package: shown as a tree too
    if command == "view", project == nil, first == nil, !choose, modelTree(target) != nil { first = target.path }
    if command == "view", project == nil, given == nil || first != nil {
        let port = arguments.first.flatMap(UInt16.init) ?? 8787
        try StartPage(code2cad: code2cad, port: port, open: !arguments.contains("--no-open"), from: from, first: first, keeps: arguments.contains(keepPort)).run()
    }
    guard let project else { throw ConfigError("No Swift package in or above \(given.map(absolute)?.path ?? here.path)") }
    if command == "view", let ready = ReadyExamples.example(for: project, code2cad: code2cad) { startRunner(project, ["view"] + arguments, ready: ready) }
    switch CompiledCode.state(of: project, code2cad: code2cad) {
    case .same: break
    case .changed where command == "view": arguments.append(CompiledCode.changedFlag)  // the viewer compiles it, with the last model to look at
    case .changed, .unknown:
        if command == "view", let viewer = Prebuilt.viewer(for: project, code2cad: code2cad) { startRunner(project, ["view"] + arguments, viewer: viewer) }
        print("Compiling \(project.module)…")
        guard try compile(project, code2cad: code2cad) else { exit(1) }
    }

    // the runner works in the project folder, so paths given here are made absolute first
    var rest = [command]
    if command == "build" {
        let folder = arguments.first.flatMap { $0.hasPrefix("--") ? nil : $0 }
        rest.append(folder.map { absolute($0).path } ?? project.folder.appendingPathComponent("out").path)
        var flags = Array(arguments.dropFirst(folder == nil ? 0 : 1))
        if let i = flags.firstIndex(of: "--params"), i + 1 < flags.count { flags[i + 1] = absolute(flags[i + 1]).path }
        rest += flags
    } else {
        rest += arguments
    }
    startRunner(project, rest)
} catch {
    print("FAILED: \(error)")
    exit(1)
}
