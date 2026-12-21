import Foundation
import Testing
import OCCTSwift
import Code2CADCore
@testable import Code2CAD

// two printed boxes apart and a bought one, built as `c2c build` does
private struct TwoBoxes: Design {
    static var parameters: [Parameter<TwoBoxes>] { [] }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly {
        func box(_ x: Double) throws -> Shape { try #require(Shape.box(origin: SIMD3(x, 0, 0), width: 10, height: 6, depth: 4)) }
        return Assembly(parts: [("lid", try box(0)), ("base", try box(30))], references: [("board", try box(60))],
                        clashes: [], notes: [], info: [], anchors: nil)
    }
}

@Suite struct ExportFolderTests {
    private func built(draft: Bool) throws -> (URL, Report) {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-export-\(UUID().uuidString)")
        let config = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        return (out, try build(TwoBoxes(), config: config, into: out, draft: draft))
    }

    private func exists(_ out: URL, _ file: String) -> Bool {
        FileManager.default.fileExists(atPath: out.appendingPathComponent(file).path)
    }

    @Test func stlAndStepGoInTheirOwnFolders() throws {
        let (out, report) = try built(draft: false)
        defer { try? FileManager.default.removeItem(at: out) }
        #expect(report.parts.map(\.file) == ["stl/lid.stl", "stl/base.stl"])
        #expect(report.references.map(\.file) == ["stl/reference/board.stl"])
        for file in ["stl/lid.stl", "stl/base.stl", "step/lid.step", "step/base.step", "stl/reference/board.stl", "step/reference/board.step", "report.json"] {
            #expect(exists(out, file), "\(file) is missing")
        }
        for file in ["lid.stl", "lid.step", "reference"] { #expect(!exists(out, file), "\(file) is in the old place") }
    }

    @Test func aDraftWritesNoStepFolder() throws {
        let (out, _) = try built(draft: true)
        defer { try? FileManager.default.removeItem(at: out) }
        #expect(exists(out, "stl/lid.stl"))
        #expect(!exists(out, "step"))
    }
}
