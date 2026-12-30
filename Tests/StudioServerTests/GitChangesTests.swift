import Foundation
import Testing
@testable import StudioServer

@Suite struct GitChangesTests {
    private func git(_ arguments: String..., in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", folder.path, "-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false"] + arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    @Test func whatIsntCommittedIsFound() throws {
        let files = FileManager.default, folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        func write(_ text: String, _ name: String) throws { try text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        #expect(GitChanges(folder: folder).lines() == nil && GitChanges(folder: folder).files() == nil)

        try write("one\ntwo\nthree\nfour\n", "Lid.swift")
        try write("gone\n", "Old.swift")
        try git("init", "-q", in: folder)
        try git("add", ".", in: folder)
        try git("commit", "-q", "-m", "First", in: folder)
        // the second line another, the third gone, one more at the end
        try write("one\n2\nfour\nfive\n", "Lid.swift")
        try write("new\nfile", "New file.swift")
        try files.removeItem(at: folder.appendingPathComponent("Old.swift"))

        let lines = try #require(GitChanges(folder: folder).lines())
        #expect(lines["Lid.swift"]?.changed == [2] && lines["Lid.swift"]?.added == [4])
        #expect(lines["Lid.swift"]?.hunks.map(\.old) == [["two", "three"], []] && lines["Lid.swift"]?.hunks.map(\.at) == [1, 3])
        #expect(lines["New file.swift"]?.added == [1, 2])
        let changed = try #require(GitChanges(folder: folder).files())
        #expect(changed == [folder.path + "/Lid.swift": "M", folder.path + "/New file.swift": "U", folder.path + "/Old.swift": "D"])
    }

    @Test func eachLineOfAChangeIsItsOwn() throws {
        let lines = try #require(GitChanges.read("""
        diff --git a/Lid.swift b/Lid.swift
        --- a/Lid.swift
        +++ b/Lid.swift
        @@ -2,2 +2,4 @@ struct Lid {
        -    var width = 30
        -    var height = 4
        +    var width = 34
        +    var rounding = 2
        +    var height = 5
        +
        @@ -9 +10,0 @@
        ---count
        """)["Lid.swift"])
        #expect(lines.changed == [2, 4] && lines.added == [3, 5] && lines.deleted == [10])
        #expect(lines.hunks.map(\.at) == [1, 2, 3, 4, 10] && lines.hunks.map(\.count) == [1, 1, 1, 1, 0])
        #expect(lines.hunks.map(\.old) == [["    var width = 30"], [], ["    var height = 4"], [], ["--count"]])
    }

    @Test func aCompileErrorIsShort() {
        #expect(Compiler.firstError("[3/5]\n/a/b/Cap.swift:8:24: error: cannot find 'x'\nmore") == "Cap.swift, line 8: cannot find 'x'")
        #expect(Compiler.firstError("nothing") == "The code could not be compiled")
    }
}
