@testable import StudioCore
import Foundation
import Testing

@Suite struct OpenFolderTests {
    // two packages with one model each in a folder, and a folder without any
    private func models() throws -> URL {
        let top = FileManager.default.temporaryDirectory.appendingPathComponent("open-\(UUID().uuidString)").resolvingSymlinksInPath()
        for name in ["cube", "lid"] {
            let sources = top.appendingPathComponent("\(name)/Sources/\(name)")
            try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
            try "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"\(name)\", targets: [.executableTarget(name: \"\(name)\")])\n"
                .write(to: top.appendingPathComponent("\(name)/Package.swift"), atomically: true, encoding: .utf8)
            try "import LetCAD\nstruct Part: Solid { var body: some Solid { Box(1) } }\n".write(to: sources.appendingPathComponent("Part.swift"), atomically: true, encoding: .utf8)
        }
        try FileManager.default.createDirectory(at: top.appendingPathComponent("notes"), withIntermediateDirectories: true)
        return top
    }

    @Test func aFolderOpensTheModelInIt() throws {
        let top = try models()
        defer { try? FileManager.default.removeItem(at: top) }
        func opened(_ path: String, recent: [String] = []) throws -> [String?]? {
            try modelToOpen(top.appendingPathComponent(path), recent: recent.map { top.appendingPathComponent($0) }).map { [$0.project.folder.lastPathComponent, $0.top?.lastPathComponent] }
        }
        #expect(try opened("lid") == ["lid", nil])
        #expect(try opened("lid/Sources/lid") == ["lid", nil])  // it's in the model
        #expect(try opened("") == ["cube", top.lastPathComponent])  // the tree shows both
        #expect(try opened("", recent: ["gone", "lid", "cube"]) == ["lid", top.lastPathComponent])  // the one used last
        #expect(try opened("notes") == nil)
    }

    // one package with a folder for each part, and no code2cad.json
    @Test func aFolderOfAPackageOpensItsOwnPart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("parts-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ text: String, _ path: String) throws {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        func package(_ names: [String]) -> String {
            "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"parts\", targets: [\(names.map { ".target(name: \"\($0)\")" }.joined(separator: ", "))])\n"
        }
        func solid(_ name: String) -> String { "import LetCAD\nstruct \(name): Solid { var body: some Solid { Box(1) } }\n" }
        func opened(_ path: String) throws -> String? {
            try Project.locate(root.appendingPathComponent(path)).map { "\($0.module) in \($0.folder.lastPathComponent)" }
        }

        // one part alone is the package's
        try write(package(["Lid"]), "Package.swift")
        try write(solid("Lid"), "Sources/Lid/Lid.swift")
        #expect(try opened("Sources/Lid") == "Lid in \(root.lastPathComponent)")

        try write(package(["Lid", "Hook", "Shared", "Pair"]), "Package.swift")
        try write(solid("Hook"), "Sources/Hook/Hook.swift")
        try write("let wall = 2.0\n", "Sources/Shared/Sizes.swift")
        try write(solid("Left") + solid("Right"), "Sources/Pair/Pair.swift")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 5)], ofItemAtPath: root.appendingPathComponent("Package.swift").path)
        #expect(try opened("Sources/Lid") == "Lid in Lid")
        #expect(try opened("Sources/Lid/Lid.swift") == "Lid in Lid")
        #expect(try opened("Sources/Hook") == "Hook in Hook")
        #expect { try opened("") } throws: { "\($0)".contains("letcad Sources/Hook, letcad Sources/Lid") || "\($0)".contains("letcad Sources/Lid, letcad Sources/Hook") }
        #expect { try opened("Sources/Pair") } throws: { "\($0)".contains("Several parts: Left, Right") }
        #expect(isModel(root.appendingPathComponent("Sources/Hook")))
        #expect(!isModel(root.appendingPathComponent("Sources/Shared")))
        #expect(!isModel(root))
        #expect(try modelToOpen(root, recent: [root.appendingPathComponent("Sources/Lid")])?.project.module == "Lid")

        // beside one that has it
        try write("{}", "Sources/Lid/code2cad.json")
        #expect(try opened("Sources/Lid") == "Lid in Lid")
        #expect(try opened("Sources/Hook") == "Hook in Hook")
    }

    @Test func insideIsByWholeNames() {
        let folder = URL(fileURLWithPath: "/a/box")
        #expect(isInside(URL(fileURLWithPath: "/a/box/lid"), folder))
        #expect(!isInside(URL(fileURLWithPath: "/a/box-2"), folder))
        #expect(!isInside(folder, folder))
    }
}
