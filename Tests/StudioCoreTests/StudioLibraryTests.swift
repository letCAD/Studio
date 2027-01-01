import Foundation
import Testing
@testable import StudioCore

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
            #expect(!package.contains("-module-cache-path"))  // Studio's .build isn't there to write in
            #expect(package.contains("-lStudioLibrary") && package.contains(studio.appendingPathComponent(".build/release").path))
        }
    }

    // letCAD has a Gear too, and a model of that name is still the project's
    @Test func aModelMayHaveTheNameOfOneInLetCAD() throws {
        try inFolder { folder in
            let root = folder.appendingPathComponent("gear")
            try write("// swift-tools-version: 6.1\nimport PackageDescription\nlet package = Package(name: \"gear\", targets: [.target(name: \"gear\")])\n", "Package.swift", in: root)
            try write("import LetCAD\n\nstruct Gear: Solid {\n    var body: some Solid { Box(20) }\n}\n", "Sources/gear/Gear.swift", in: root)
            let project = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/gear"), module: "gear")
            #expect(try writeHarness(project, code2cad: folder) == [])
            let main = try String(contentsOf: project.harness.appendingPathComponent("Sources/\(project.runnerName)/main.swift"), encoding: .utf8)
            #expect(main.contains("@testable import struct gear.Gear"))
        }
    }

    @Test func importingOCCTSwiftSaysWhatToImportInstead() throws {
        try inFolder { folder in
            let root = folder.appendingPathComponent("cube")
            try write("// swift-tools-version: 6.1\nimport PackageDescription\nlet package = Package(name: \"cube\", targets: [.target(name: \"cube\")])\n", "Package.swift", in: root)
            let project = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/cube"), module: "cube")
            for (line, asked) in [("import OCCTSwift", true), ("  @preconcurrency import struct OCCTSwift.Shape", true), ("import Kernel", false), ("// import OCCTSwift", false)] {
                try write("import LetCAD\n\(line)\nstruct Cube: Solid {\n    var body: some Solid { Box(20) }\n}\n", "Sources/cube/Cube.swift", in: root)
                let problems = try writeHarness(project, code2cad: folder)
                #expect(problems.contains { $0.contains("Cube.swift imports OCCTSwift") && $0.contains("Import Kernel") } == asked)
            }
        }
    }

    // what Swift keeps of the modules, which a Studio before kept in each project
    @Test func projectsShareWhatSwiftKeeps() throws {
        guard StudioLibrary.canShare else { return }
        try inFolder { folder in
            let studio = folder.appendingPathComponent("studio")
            try write("", ".build/studio-library.txt", in: studio)
            for name in ["cube", "gear"] {
                let root = folder.appendingPathComponent(name)
                try write("// swift-tools-version: 6.1\nimport PackageDescription\nlet package = Package(name: \"\(name)\", targets: [.target(name: \"\(name)\")])\n", "Package.swift", in: root)
                try write("import LetCAD\n\nstruct Part: Solid {\n    var body: some Solid { Box(20) }\n}\n", "Sources/\(name)/Part.swift", in: root)
                let project = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/\(name)"), module: name)
                // as Swift 6.4 leaves it
                let build = project.harness.appendingPathComponent(".build"), files = FileManager.default
                try files.createDirectory(at: build.appendingPathComponent("out/Products/Debug"), withIntermediateDirectories: true)
                try files.createSymbolicLink(atPath: build.appendingPathComponent("debug").path, withDestinationPath: "out/Products/Debug")
                _ = try writeHarness(project, code2cad: studio)
                let package = try String(contentsOf: project.harness.appendingPathComponent("Package.swift"), encoding: .utf8)
                #expect(package.contains("\"-module-cache-path\", \"\(studio.appendingPathComponent(".build/project-modules").resolvingSymlinksInPath().path)\""))
                #expect(try files.contentsOfDirectory(atPath: build.path) == [])  // nor the link, which Swift wouldn't replace
                #expect(StudioLibrary(studio).compiling(project.runnerName, of: project)[1].contains("--build-system native"))
            }
        }
    }

    // instead of Swift: takes a moment, and writes the file that is asked for with -o
    private static let pretending = "env() { sleep 0.3; while [ $# -gt 0 ]; do [ \"$1\" = -o ] && echo made > \"$2\"; shift; done; true; }; "

    // two Studios opened after an update, the second while the first builds
    @Test func twoCanBuildItAtOnce() throws {
        guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil else { return }
        try inFolder { studio in
            for file in ["Package.swift", "Package.resolved"] { try write("", file, in: studio) }
            let library = StudioLibrary(studio)
            let shells = try [0, 0.15].map { wait in
                Thread.sleep(forTimeInterval: wait)
                let shell = Process()
                shell.executableURL = URL(fileURLWithPath: "/bin/sh")
                shell.arguments = ["-c", Self.pretending + library.alone[1]]
                try shell.run()
                return shell
            }
            for shell in shells {
                shell.waitUntilExit()
                #expect(shell.terminationStatus == 0)
            }
            #expect(library.isBuilt)
            let left = try FileManager.default.contentsOfDirectory(atPath: studio.appendingPathComponent(".build").path)
            #expect(left.sorted() == ["studio-library.txt", "studio-viewer"])
        }
    }

    // Xcode's Swift can't read what swift.org's built
    @Test func isBuiltAgainWhenAnotherSwiftBuiltIt() throws {
        guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil else { return }
        try inFolder { studio in
            for file in ["Package.swift", "Package.resolved"] { try write("", file, in: studio) }
            let library = StudioLibrary(studio)
            func build(_ swift: String) throws {
                let shell = Process()
                shell.executableURL = URL(fileURLWithPath: "/bin/sh")
                shell.arguments = ["-c", swift + library.alone[1]]
                try shell.run()
                shell.waitUntilExit()
            }
            try build(Self.pretending)
            #expect(library.isBuilt)
            #expect(!library.isOfAnotherSwift("Fin.swift:2:8: error: cannot find 'x' in scope") && library.isBuilt)
            #expect(library.isOfAnotherSwift("Fin.swift:2:8: error: compiled module was created by a different version of the compiler ''; rebuild 'LetCAD' and try again: /a") && !library.isBuilt)
            #expect(library.isOfAnotherSwift("Fin.swift:2:8: error: module compiled with Swift 6.4.2 cannot be imported by the Swift 6.3.2 compiler: /a"))
            // stopped or failed halfway, what is there may be of either Swift, though it was built before
            try build(Self.pretending)
            try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: studio.appendingPathComponent("Package.swift").path)
            try build("env() { false; }; ")
            try FileManager.default.setAttributes([.modificationDate: Date() - 100], ofItemAtPath: studio.appendingPathComponent("Package.swift").path)
            #expect(!library.isBuilt)
        }
    }

    // `make app` in a terminal with another Swift replaces a module, and leaves the mark
    @Test func isBuiltAgainWhenAModuleIsOfAnotherSwift() throws {
        guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil else { return }
        try inFolder { studio in
            for file in ["Package.swift", "Package.resolved"] { try write("", file, in: studio) }
            let library = StudioLibrary(studio), shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", Self.pretending + library.alone[1]]
            try shell.run()
            shell.waitUntilExit()
            let swift = try #require(library.version.split(separator: "\n").first.map(String.init))
            for path in ["StudioCore.swiftmodule/arm64-apple-macos.swiftmodule", "Modules/LetCAD.swiftmodule"] {
                for (made, isBuilt) in [(swift, true), ("Apple Swift version 5.9 (swift-5.9-RELEASE)", false), ("not said", true)] {
                    try write("\u{1}6.4(6.4)/\(made)\u{0}", ".build/release/" + path, in: studio)
                    #expect(library.isBuilt == isBuilt, "\(path) \(made)")
                }
            }
        }
    }

    // the mark says what it was built with; the page's files are read when it runs, so they aren't part of it
    @Test func isBuiltAgainWhenStudioChanged() throws {
        guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil else { return }
        try inFolder { studio in
            let library = StudioLibrary(studio), old = Date() - 100
            for file in ["Package.swift", "Package.resolved", "Sources/StudioServer/Server/Server.swift", "Sources/StudioServer/viewer/viewer.js"] {
                try write("", file, in: studio)
                try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: studio.appendingPathComponent(file).path)
            }
            #expect(!library.isBuilt && library.alone[1].contains("swift build"))
            // as its command writes it, without the build
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", Self.pretending + library.alone[1]]
            try shell.run()
            shell.waitUntilExit()
            #expect(shell.terminationStatus == 0 && library.isBuilt && library.alone[1] == "true")
            try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: studio.appendingPathComponent("Sources/StudioServer/viewer/viewer.js").path)
            #expect(library.isBuilt)
            try FileManager.default.setAttributes([.modificationDate: Date() + 5], ofItemAtPath: studio.appendingPathComponent("Sources/StudioServer/Server/Server.swift").path)
            #expect(!library.isBuilt)
        }
    }
}
