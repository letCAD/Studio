import Foundation
import Testing
@testable import StudioCore

@Suite struct NewProjectTests {
    private let studio = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private var examples: URL { studio.appendingPathComponent("Examples") }

    private func inFolder(_ test: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.standardizedFileURL.appendingPathComponent("projects-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try test(folder)
    }

    @Test func anExampleOpensAsACopy() throws {
        try inFolder { folder in
            let example = folder.appendingPathComponent("examples/cube"), projects = folder.appendingPathComponent("projects")
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("examples"), withIntermediateDirectories: true)
            _ = try NewProject.copy(of: examples.appendingPathComponent("cube"), in: folder.appendingPathComponent("examples"))
            for made in [".build/debug", "out"] { try FileManager.default.createDirectory(at: example.appendingPathComponent(made), withIntermediateDirectories: true) }

            let copy = try NewProject.copy(of: example, in: projects)
            #expect(copy.path == projects.appendingPathComponent("cube").path)
            #expect(try FileManager.default.contentsOfDirectory(atPath: projects.path) == ["cube"])
            #expect(try Set(FileManager.default.contentsOfDirectory(atPath: copy.path)) == ["Package.swift", "Sources", ".gitignore"])

            // the same one again, also once it was built, until something in it changed
            try FileManager.default.createDirectory(at: copy.appendingPathComponent(".build"), withIntermediateDirectories: true)
            #expect(try NewProject.copy(of: example, in: projects).path == copy.path)
            let code = copy.appendingPathComponent("Sources/cube/Cube.swift"), original = example.appendingPathComponent("Sources/cube/Cube.swift")
            let before = try String(contentsOf: original, encoding: .utf8)
            try (before + "// mine\n").write(to: code, atomically: true, encoding: .utf8)
            #expect(try NewProject.copy(of: example, in: projects).lastPathComponent == "cube-2")
            #expect(try String(contentsOf: original, encoding: .utf8) == before)
            #expect(try String(contentsOf: code, encoding: .utf8).hasSuffix("// mine\n"))
        }
    }

    // or every example would be compiled instead of opening at once
    @Test func aCopyIsStillTheExampleThatIsReady() throws {
        try inFolder { folder in
            for name in ["cube", "battery-case", "planetary-gearbox"] {
                let example = examples.appendingPathComponent(name)
                let original = try #require(try Project.locate(example))
                let version = folder.appendingPathComponent("version"), root = version.appendingPathComponent(original.module)
                try FileManager.default.createDirectory(at: root.appendingPathComponent("Sources"), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: original.sources, to: root.appendingPathComponent("Sources/\(original.module)"))
                FileManager.default.createFile(atPath: version.appendingPathComponent(ReadyExamples.program).path, contents: nil, attributes: [.posixPermissions: 0o755])

                var copy = try NewProject.copy(of: example, in: folder.appendingPathComponent("projects"))
                for _ in 0..<2 {  // and beside a changed one, in a folder of another name
                    let mine = try #require(try modelToOpen(copy)).project
                    let ready = try #require(ReadyExamples.Example(mine, in: version))
                    #expect(ready.answers(for: mine) && ready.isUnchanged(in: mine))
                    try "changed".write(to: copy.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
                    copy = try NewProject.copy(of: example, in: folder.appendingPathComponent("projects"))
                }
            }
        }
    }

    @Test func everyExampleHasAPicture() {
        let names = NewProject.examples(in: examples).map(\.name)
        #expect(names.contains("cube"))
        for name in names {
            #expect(FileManager.default.fileExists(atPath: studio.appendingPathComponent("Sources/StudioServer/viewer/examples/\(name).png").path), "make example-pictures")
        }
        #expect(NewProject.examples(in: examples).first { $0.name == "battery-case" }?.title == "Battery case")
    }

    @Test func aNewProjectIsAModel() throws {
        try inFolder { folder in
            let made = try NewProject.create(" phone  hook ", in: folder)
            #expect(made.lastPathComponent == "phone-hook")
            let project = try #require(try modelToOpen(made)).project
            #expect(project.module == "phonehook")
            #expect(try #require(project.texts()["PhoneHook.swift"]).contains("struct PhoneHook: Solid"))
            #expect(throws: NewProject.Problem.self) { try NewProject.create("phone hook", in: folder) }
            for bad in ["", "  ", ".hidden", "a/b", "../up"] { #expect(throws: NewProject.Problem.self) { try NewProject.create(bad, in: folder) } }
            #expect(NewProject.freeName(in: folder) == "my-part")
            _ = try NewProject.create("my-part", in: folder)
            #expect(NewProject.freeName(in: folder) == "my-part-2")
        }
    }

    @Test func itsNamesInCodeAreFree() {
        for (name, type) in [("box", "BoxModel"), ("Parts", "PartsModel"), ("3d-stand", "Part3dStand"), ("étagère", "Etagere"), ("usb hub", "UsbHub"), ("studio", "Studio"), ("Studio server", "StudioServerModel"), ("!", "PartModel")] {
            #expect(NewProject.codeNames(name) == (type.lowercased(), type))
        }
    }
}
