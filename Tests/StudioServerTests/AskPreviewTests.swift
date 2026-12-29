@testable import StudioServer
import StudioCore
import Foundation
import Testing

@Suite struct AskPreviewTests {
    @Test func aSuggestionIsTriedInACopy() throws {
        let files = FileManager.default, folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        func write(_ text: String, _ path: String) throws {
            let file = folder.appendingPathComponent(path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        func text(_ path: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8) }
        try write("package", "mine/Package.swift")
        try write("box", "mine/Sources/hook/Hook.swift")
        try write("step", "mine/parts/pcb.step")
        try write("old", "mine/out/stl/hook.stl")
        try write("built", "mine/.build/program")
        try write("kept", "copy/.build/program")
        try write("from the last answer", "copy/Sources/hook/Lid.swift")

        let root = folder.appendingPathComponent("mine")
        let mine = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/hook"), module: "hook")
        let copy = try AskPreview.copy(mine, to: folder.appendingPathComponent("copy"))
        try apply([FileEdit(file: "Sources/hook/Hook.swift", text: "box", changes: [.init(at: 0, old: "box", new: "hook")])], in: copy.root)

        #expect(copy.sources.path == folder.appendingPathComponent("copy/Sources/hook").standardizedFileURL.path && copy.module == "hook")
        #expect(text("copy/Sources/hook/Hook.swift") == "hook" && text("mine/Sources/hook/Hook.swift") == "box")
        #expect(text("copy/parts/pcb.step") == "step")  // a model can read files beside its code
        #expect(text("copy/out/stl/hook.stl") == nil && text("copy/Sources/hook/Lid.swift") == nil)
        #expect(text("copy/.build/program") == "kept")
    }
}
