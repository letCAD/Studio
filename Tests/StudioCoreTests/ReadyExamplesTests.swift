import Foundation
import Testing
@testable import StudioCore

@Suite struct ReadyExamplesTests {
    private let cube = "import LetCAD\n\nstruct Cube: Solid {\n    var side = 20.0  // 5...60\n    let hole = 4.0\n    var body: some Solid { Box(side) }\n}\n"

    // a package of one model, in a new folder
    private func project(_ code: String, in folder: URL) throws -> Project {
        let sources = folder.appendingPathComponent("Sources/cube")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try code.write(to: sources.appendingPathComponent("Cube.swift"), atomically: true, encoding: .utf8)
        try "// swift-tools-version: 6.1\nimport PackageDescription\nlet package = Package(name: \"cube\", targets: [.target(name: \"cube\")])\n"
            .write(to: folder.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        return Project(root: folder, folder: folder, sources: sources, module: "cube")
    }

    private func inFolder(_ test: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ready-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try test(folder)
    }

    @Test func answersForItsExampleWithOtherNumbers() throws {
        try inFolder { folder in
            let version = folder.appendingPathComponent("version")
            _ = try project(cube, in: version.appendingPathComponent("cube"))
            let mine = try project(cube.replacing("20.0", with: "30.0").replacing("4.0", with: "5.0"), in: folder.appendingPathComponent("mine"))
            #expect(ReadyExamples.Example(mine, in: version) == nil)  // no program
            FileManager.default.createFile(atPath: version.appendingPathComponent(ReadyExamples.program).path, contents: nil, attributes: [.posixPermissions: 0o755])
            let found = try #require(ReadyExamples.Example(mine, in: version))
            #expect(found.answers(for: mine) && !found.isUnchanged(in: mine))
            // somebody's own model of that name
            let other = try project("import LetCAD\n\nstruct Cube: Solid {\n    var body: some Solid { Cylinder(diameter: 4, height: 9) }\n}\n", in: folder.appendingPathComponent("other"))
            #expect(try #require(ReadyExamples.Example(other, in: version)).answers(for: other) == false)
        }
    }

    @Test func oneProgramHasEveryExample() throws {
        try inFolder { folder in
            let one = try project(cube, in: folder.appendingPathComponent("one"))
            let package = folder.appendingPathComponent("package")
            try writeReadyExamples([one], code2cad: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(), to: package)
            let main = try String(contentsOf: package.appendingPathComponent("Sources/\(ReadyExamples.program)/main.swift"), encoding: .utf8)
            #expect(main.contains("\"cube\": { cube_Runner.run($0) }"))
            let runner = try String(contentsOf: package.appendingPathComponent("Sources/cube_Runner/Run.swift"), encoding: .utf8)
            #expect(runner.contains("public func run(_ example: StudioServer.Example) -> Never"))
            #expect(!runner.contains(folder.path))  // it runs on other computers
        }
    }

    @Test func aChangedStudioHasNoVersion() throws {
        try inFolder { folder in #expect(ReadyExamples.version(of: folder) == nil) }
    }
}
