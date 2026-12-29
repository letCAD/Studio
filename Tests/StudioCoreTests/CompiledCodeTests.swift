import Foundation
import Testing
@testable import StudioCore

@Suite struct CompiledCodeTests {
    // a project that was compiled, and a Studio with its library built
    private func inFolder(_ test: (Project, _ studio: URL) throws -> Void) throws {
        let files = FileManager.default, folder = files.temporaryDirectory.appendingPathComponent("compiled-\(UUID().uuidString)")
        defer { try? files.removeItem(at: folder) }
        let root = folder.appendingPathComponent("cube"), sources = root.appendingPathComponent("Sources/cube"), studio = folder.appendingPathComponent("studio")
        let project = Project(root: root, folder: root, sources: sources, module: "cube")
        for place in [sources, project.runner.deletingLastPathComponent(), studio.appendingPathComponent(".build")] { try files.createDirectory(at: place, withIntermediateDirectories: true) }
        try "struct Cube {}".write(to: sources.appendingPathComponent("Cube.swift"), atomically: true, encoding: .utf8)
        try "{}".write(to: root.appendingPathComponent("code2cad.json"), atomically: true, encoding: .utf8)
        try "program".write(to: project.runner, atomically: true, encoding: .utf8)
        try "Swift\n1".write(to: studio.appendingPathComponent(".build/studio-library.txt"), atomically: true, encoding: .utf8)
        try test(project, studio)
    }

    private func name(_ state: CompiledCode.State) -> String {
        switch state { case .same: "same"; case .changed: "changed"; case .unknown: "unknown" }
    }

    @Test func aProjectThatDidNotChangeNeedsNoCompiler() throws {
        try inFolder { project, studio in
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "unknown")  // never compiled by a Studio that tells
            try #require(CompiledCode(project)).keep(for: project, code2cad: studio)
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "same")
            // what is built or hidden isn't its code
            for name in ["out", "prebuilt"] {
                let built = project.root.appendingPathComponent(name)
                try FileManager.default.createDirectory(at: built, withIntermediateDirectories: true)
                try "{}".write(to: built.appendingPathComponent("report.json"), atomically: true, encoding: .utf8)
            }
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "same")
        }
    }

    @Test func theLastProgramKnowsTheCodeItIsOf() throws {
        try inFolder { project, studio in
            try #require(CompiledCode(project)).keep(for: project, code2cad: studio)
            let file = project.sources.appendingPathComponent("Cube.swift")
            try "struct Cubes {}".write(to: file, atomically: true, encoding: .utf8)
            guard case .changed(let last) = CompiledCode.state(of: project, code2cad: studio) else { Issue.record("not changed"); return }
            #expect(last.texts == ["Cube.swift": "struct Cube {}", "code2cad.json": "{}"])
            #expect(CompiledCode.last(of: project)?.texts == last.texts)
            // a file it didn't have
            try "struct Cube {}".write(to: file, atomically: true, encoding: .utf8)
            try #require(CompiledCode(project)).keep(for: project, code2cad: studio)
            try "".write(to: project.sources.appendingPathComponent("Lid.swift"), atomically: true, encoding: .utf8)
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "changed")
        }
    }

    @Test func anotherLibraryOrProgramIsCompiledAgain() throws {
        try inFolder { project, studio in
            try #require(CompiledCode(project)).keep(for: project, code2cad: studio)
            let mark = studio.appendingPathComponent(".build/studio-library.txt")
            try "Swift\n2".write(to: mark, atomically: true, encoding: .utf8)
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "unknown")
            try "Swift\n1".write(to: mark, atomically: true, encoding: .utf8)
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "same")
            // Studio's code changed since its library was built
            let code = studio.appendingPathComponent("Sources/StudioServer")
            try FileManager.default.createDirectory(at: code, withIntermediateDirectories: true)
            try "".write(to: code.appendingPathComponent("Run.swift"), atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: code.appendingPathComponent("Run.swift").path)
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "unknown")
            try FileManager.default.removeItem(at: code)
            // a compile nobody finished
            try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: project.runner.path)
            #expect(name(CompiledCode.state(of: project, code2cad: studio)) == "unknown")
        }
    }

    @Test func whatIsBehindALinkCannotBeTold() throws {
        try inFolder { project, _ in
            try FileManager.default.createSymbolicLink(at: project.sources.appendingPathComponent("Shared.swift"), withDestinationURL: project.root.appendingPathComponent("code2cad.json"))
            #expect(CompiledCode(project) == nil)
        }
    }

    @Test func aClosedViewerLeavesNothing() throws {
        try inFolder { project, _ in
            let build = project.root.appendingPathComponent(".build"), files = FileManager.default
            for name in ["preview-cube-8787", "preview-cube-8790", "preview-cube-lid-8791"] { try files.createDirectory(at: build.appendingPathComponent(name), withIntermediateDirectories: true) }
            #expect(project.viewerPorts() == [8787, 8790])  // not those of the model cube-lid
            project.removeViewer(on: 8787)
            #expect(project.viewerPorts() == [8790])
            #expect(files.fileExists(atPath: project.runner.path) && files.fileExists(atPath: build.appendingPathComponent("preview-cube-lid-8791").path))
        }
    }
}
