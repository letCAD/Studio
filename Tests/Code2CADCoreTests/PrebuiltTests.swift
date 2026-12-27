import Foundation
import Testing
@testable import Code2CADCore

@Suite struct PrebuiltTests {
    private let files = FileManager.default

    private func inFolder(_ test: (URL) throws -> Void) throws {
        let folder = files.temporaryDirectory.appendingPathComponent("prebuilt-\(UUID().uuidString)")
        defer { try? files.removeItem(at: folder) }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try test(folder)
    }

    private func write(_ text: String, _ file: URL) throws {
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    @Test func onlyWhatChangedIsWritten() throws {
        try inFolder { folder in
            let out = folder.appendingPathComponent("out"), kept = folder.appendingPathComponent("prebuilt")
            for name in ["lid", "base"] { try write(name, out.appendingPathComponent("stl/\(name).stl")) }
            try write("large", out.appendingPathComponent("step/lid.step"))
            try Prebuilt.write(["stl/lid.stl", "stl/base.stl"], report: Data("1".utf8), from: out, to: kept)
            #expect(Set(try files.subpathsOfDirectory(atPath: kept.path)) == [".gitattributes", "report.json", "stl", "stl/lid.stl", "stl/base.stl"])

            let old = Date(timeIntervalSince1970: 1_000_000), lid = kept.appendingPathComponent("stl/lid.stl"), report = kept.appendingPathComponent("report.json")
            for file in [lid, report] { try files.setAttributes([.modificationDate: old], ofItemAtPath: file.path) }
            try write("foot", out.appendingPathComponent("stl/foot.stl"))
            try Prebuilt.write(["stl/lid.stl", "stl/foot.stl"], report: Data("1".utf8), from: out, to: kept)
            #expect(modified(lid) == old && modified(report) == old)
            #expect(Set(try files.subpathsOfDirectory(atPath: kept.path)) == [".gitattributes", "report.json", "stl", "stl/lid.stl", "stl/foot.stl"])  // a part that is gone goes
        }
    }

    // its viewer is made with Studio's library, so while that has to be built the project is compiled as before
    @Test func isShownOnceStudioHasItsViewer() throws {
        guard ProcessInfo.processInfo.environment["LETCAD_HOME"] == nil else { return }
        try inFolder { folder in
            let studio = folder.appendingPathComponent("studio"), root = folder.appendingPathComponent("cube"), program = studio.appendingPathComponent(".build/studio-viewer")
            let project = Project(root: root, folder: root, sources: root.appendingPathComponent("Sources/cube"), module: "cube")
            try write("", program)
            try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
            try write("Swift\n1", studio.appendingPathComponent(".build/studio-library.txt"))
            #expect(Prebuilt.viewer(for: project, code2cad: studio) == nil)
            try write("{}", root.appendingPathComponent("prebuilt/report.json"))
            #expect(Prebuilt.viewer(for: project, code2cad: studio)?.path == program.path)
            #expect(project.builds().map(\.folder.lastPathComponent) == ["prebuilt"])  // for its picture
            try files.removeItem(at: studio.appendingPathComponent(".build/studio-library.txt"))
            #expect(Prebuilt.viewer(for: project, code2cad: studio) == nil)
        }
    }
}
