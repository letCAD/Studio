@testable import Code2CADCore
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

    @Test func insideIsByWholeNames() {
        let folder = URL(fileURLWithPath: "/a/box")
        #expect(isInside(URL(fileURLWithPath: "/a/box/lid"), folder))
        #expect(!isInside(URL(fileURLWithPath: "/a/box-2"), folder))
        #expect(!isInside(folder, folder))
    }
}
