import Foundation
import Testing
@testable import Code2CADCore

@Suite struct StudioLibraryTests {
    private func inFolder(_ test: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("it's a library-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try test(folder)
    }

    private func write(_ text: String, _ path: String, in folder: URL) throws {
        let file = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    // so OpenCascade isn't in every project's .build
    @Test func aProjectIsCompiledWithTheLibraryAndNoPackages() throws {
        try inFolder { folder in
            let studio = folder.appendingPathComponent("studio"), root = folder.appendingPathComponent("cube")
            try write("// swift-tools-version: 6.1\nimport PackageDescription\nlet package = Package(name: \"cube\", targets: [.target(name: \"cube\")])\n", "Package.swift", in: root)
            try write("import LetCAD\n\nstruct Cube: Solid {\n    var side = 20.0  // 5...60\n    var body: some Solid { Box(side) }\n}\n", "Sources/cube/Cube.swift", in: root)
            let project = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/cube"), module: "cube")
            #expect(try writeHarness(project, code2cad: studio) == [])
            let package = try String(contentsOf: project.harness.appendingPathComponent("Package.swift"), encoding: .utf8)
            #expect(!package.contains(".package("))
            #expect(package.contains(studio.appendingPathComponent(".build/release/Modules").path))  // where Swift before 6.4 puts them
            #expect(package.contains("-lStudioLibrary") && package.contains(studio.appendingPathComponent(".build/release").path))
        }
    }

    // the mark says what it was built with; the page's files are read when it runs, so they aren't part of it
    @Test func isBuiltAgainWhenStudioChanged() throws {
        guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil else { return }
        try inFolder { studio in
            let library = StudioLibrary(studio), old = Date() - 100
            for file in ["Package.swift", "Package.resolved", "Sources/Code2CAD/Server.swift", "Sources/Code2CAD/viewer/viewer.js"] {
                try write("", file, in: studio)
                try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: studio.appendingPathComponent(file).path)
            }
            #expect(!library.isBuilt && library.alone[1].contains("swift build"))
            // as its command writes it, without the build
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", "env() { :; }; " + library.alone[1]]
            try shell.run()
            shell.waitUntilExit()
            #expect(shell.terminationStatus == 0 && library.isBuilt && library.alone[1] == "true")
            try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: studio.appendingPathComponent("Sources/Code2CAD/viewer/viewer.js").path)
            #expect(library.isBuilt)
            try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: studio.appendingPathComponent("Sources/Code2CAD/Server.swift").path)
            #expect(!library.isBuilt)
        }
    }
}
