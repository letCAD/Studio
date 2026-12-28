import Code2CADCore
import Foundation
import Thumbnails

// the examples ready to open, for this version of Studio: `make install` asks
func fetchExamples() -> Never {
    print("Downloading the examples, ready to open…")
    switch ReadyExamples.fetch(code2cad: code2cad) {
    case .here, .downloaded: print("The examples are ready")
    case .none: print("They aren't there for this version of Studio, so an example is compiled when it's opened first")
    }
    exit(0)
}

// Makes that download from the code here, in a folder: GitHub does, see .github/workflows/examples.yml. Prints the archive
func makeExamples(_ folder: URL) throws -> Never {
    let files = FileManager.default
    guard let version = ReadyExamples.version(of: code2cad) else { throw ConfigError("Studio's code has changes that aren't committed") }
    let examples = try files.contentsOfDirectory(at: code2cad.appendingPathComponent("Examples"), includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
    let projects = try examples.compactMap { try Project.locate($0) }.filter { $0.folder == $0.root }
    let package = folder.appendingPathComponent("package"), whole = folder.appendingPathComponent(version)
    try writeReadyExamples(projects, code2cad: code2cad, to: package)

    // made for speed, unlike a project's own program, which has to compile fast
    var build = ["build", "--package-path", package.path, "--configuration", "release", "--product", ReadyExamples.program, "-Xswiftc", "-enable-testing"]
    #if os(Linux)
    build.append("--static-swift-stdlib")  // Swift's own libraries may be others where it runs; a Mac has them
    #endif
    try tell("swift", build)
    try? files.removeItem(at: whole)
    try files.createDirectory(at: whole, withIntermediateDirectories: true)
    let program = whole.appendingPathComponent(ReadyExamples.program)
    try files.copyItem(at: package.appendingPathComponent(".build/release/\(ReadyExamples.program)").resolvingSymlinksInPath(), to: program)
    try tell("strip", ["-x", program.path])  // a Mac's strip signs it again
    for project in projects {
        let root = whole.appendingPathComponent(project.module)
        try files.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try files.copyItem(at: project.sources, to: root.appendingPathComponent("Sources/\(project.module)"))
        for name in ["Package.swift", "code2cad.json"] where files.fileExists(atPath: project.root.appendingPathComponent(name).path) {
            try files.copyItem(at: project.root.appendingPathComponent(name), to: root.appendingPathComponent(name))
        }
        let shapes = root.appendingPathComponent("shapes")
        try tell(program.path, [project.module, project.root.path, code2cad.path, "build", shapes.path], in: project.folder)
        try? files.removeItem(at: shapes.appendingPathComponent("step"))  // large, and the viewer makes them anyway
        for name in try files.contentsOfDirectory(atPath: shapes.path) where name.hasSuffix(".step") { try files.removeItem(at: shapes.appendingPathComponent(name)) }
        guard let picture = Thumbnail.png(of: project, builtIn: shapes) else { throw ConfigError("No picture of \(project.module)") }
        try picture.write(to: root.appendingPathComponent("picture.png"))
        try tell(program.path, [project.module, project.root.path, code2cad.path, "changes"], in: project.folder)  // the longest step
    }
    try addLicences(to: whole, checkouts: package.appendingPathComponent(".build/checkouts"))
    let archive = folder.appendingPathComponent(ReadyExamples.archive(version))
    try tell("tar", ["-cJf", archive.path, "-C", whole.path, "."])
    print(archive.path)
    exit(0)
}

// OpenCascade and the others are in the program, and their licences ask for their text and source to go with it
private func addLicences(to whole: URL, checkouts: URL) throws {
    let folder = whole.appendingPathComponent("licences"), occtswift = checkouts.appendingPathComponent("OCCTSwift")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, file) in [
        ("letCAD Studio.txt", code2cad.appendingPathComponent("LICENSE")),
        ("letCAD.txt", checkouts.appendingPathComponent("letCAD/LICENSE")),
        ("LGPL 2.1, OCCTSwift and Open CASCADE.txt", occtswift.appendingPathComponent("LICENSE")),
        ("Open CASCADE exception.md", occtswift.appendingPathComponent("OCCT_LGPL_EXCEPTION.md")),
        ("RapidJSON.txt", code2cad.appendingPathComponent("docs/licences/RapidJSON.txt")),
    ] { try FileManager.default.copyItem(at: file, to: folder.appendingPathComponent(name)) }
    func revision(_ folder: URL) throws -> String {
        guard let found = ReadyExamples.git(["rev-parse", "HEAD"], in: folder) else { throw ConfigError("No git revision of \(folder.path)") }
        return found
    }
    try """
    The program studio-examples makes use of Open CASCADE Technology and OCCTSwift. Both are under the GNU LGPL 2.1, Open
    CASCADE with an exception, and their copyright stays with their authors. letCAD Studio and letCAD are under the MIT licence,
    and so is RapidJSON, which Open CASCADE has in it.

    What it was made from:
    - Open CASCADE Technology 8.0.2, with its patches: OCCT-V8_0_2-source.tar.gz in https://github.com/letCAD/OCCTSwift/releases/tag/kernel-8.0.2-c2
    - OCCTSwift: https://github.com/letCAD/OCCTSwift/tree/\(revision(occtswift))
    - letCAD: https://github.com/letCAD/letCAD/tree/\(revision(checkouts.appendingPathComponent("letCAD")))
    - letCAD Studio: https://github.com/letCAD/Studio/tree/\(revision(code2cad))

    To make it again, also with a changed Open CASCADE or OCCTSwift, run `letcad make-examples <folder>` in a clone of Studio.

    """.write(to: folder.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
}

private func tell(_ program: String, _ arguments: [String], in folder: URL? = nil) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [program] + arguments
    process.environment = harnessEnvironment
    if let folder { process.currentDirectoryURL = folder }
    process.standardOutput = FileHandle.standardError
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw ConfigError("\(([program] + arguments).joined(separator: " ")) failed") }
}
