import Foundation
import Testing
@testable import Code2CADCore

@Suite struct FileEditsTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("edits-\(UUID().uuidString)")

    private func make(_ files: [String: String]) throws {
        for (name, text) in files {
            let file = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
    }
    private func now() throws -> [String: String] {
        var all: [String: String] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: root.path) where name.contains(".") { all[name] = try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8) }
        return all
    }
    private let files = ["a/Cup.swift": "struct Cup {}\r\n// é Cup", "code2cad.json": "{\"match\": \"cup\"}\n", "a/Cap.swift": "Cap"]
    private var edits: [FileEdit] {
        [FileEdit(file: "a/Cup.swift", to: "a/Shell.swift", text: files["a/Cup.swift"]!, changes: [.init(at: 7, old: "Cup", new: "Shell")]),
         FileEdit(file: "code2cad.json", text: files["code2cad.json"]!, changes: [.init(at: 11, old: "cup", new: "shell")])]
    }

    @Test func thereAndBack() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try make(files)
        let done = ["a/Shell.swift": "struct Shell {}\r\n// é Cup", "code2cad.json": "{\"match\": \"shell\"}\n", "a/Cap.swift": "Cap"]
        try apply(edits, in: root)
        #expect(try now() == done)
        try apply(edits.map(\.reversed), in: root)
        #expect(try now() == files)
        try apply(edits.map(\.reversed.reversed), in: root)
        #expect(try now() == done)
    }

    @Test func nothingWhenAFileIsAnother() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try make(files.merging(["code2cad.json": "{\"match\": \"cup\"} \n"]) { $1 })
        let before = try now()
        #expect(throws: FileEditProblem.changed("code2cad.json")) { try apply(edits, in: root) }
        #expect(try now() == before)
    }

    @Test func neverOverAFile() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try make(files.merging(["a/Shell.swift": "mine"]) { $1 })
        let before = try now()
        #expect(throws: FileEditProblem.exists("a/Shell.swift")) { try apply(edits, in: root) }
        #expect(try now() == before)
    }

    // root can write anywhere
    @Test(.enabled(if: geteuid() != 0)) func putBackWhenAWriteFails() throws {
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path); try? FileManager.default.removeItem(at: root) }
        try make(files)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)  // code2cad.json can't be replaced
        #expect(throws: FileEditProblem.self) { try apply(edits, in: root) }
        #expect(try now() == files)
    }

    @Test func onlyTheCaseOfAName() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try make(["Cup.swift": "Cup"])
        let edit = FileEdit(file: "Cup.swift", to: "CUP.swift", text: "Cup", changes: [.init(at: 0, old: "Cup", new: "CUP")])
        try apply([edit], in: root)
        #expect(try now() == ["CUP.swift": "CUP"])
        try apply([edit.reversed], in: root)
        #expect(try now() == ["Cup.swift": "Cup"])
    }
}
