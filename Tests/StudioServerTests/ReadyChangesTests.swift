import StudioCore
import Foundation
import Testing
@testable import StudioServer

@Suite struct ReadyChangesTests {
    private let square: [Float] = [0, 0, 0, 10, 0, 0, 10, 10, 0, 0, 0, 0, 10, 10, 0, 0, 10, 0.125]

    private func inFolder(_ test: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("changes-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try test(folder)
    }

    @Test func areReadAsTheyWereWritten() throws {
        try inFolder { folder in
            let lid = ChangedPart(name: "lid", moves: false, positions: square, rates: [nil, -0.5]), cup = ChangedPart(name: "cup", moves: true, positions: square, rates: [1, nil])
            try ReadyChanges.write(["side": [lid, cup], "unused": [], "count": nil], to: folder)
            let changes = try #require(ReadyChanges(in: folder))
            guard case .parts(let parts) = changes.answer("side") else { Issue.record("no parts"); return }
            #expect(parts.map(\.name) == ["lid", "cup"] && parts.map(\.moves) == [false, true])
            #expect(parts[0].positions == square && parts[0].rates == [nil, -0.5] && parts[1].rates == [1, nil])
            guard case .parts(let none) = changes.answer("unused"), none.isEmpty else { Issue.record("it changes nothing"); return }
            guard case .none = changes.answer("count") else { Issue.record("it couldn't be built"); return }
            guard case .unknown = changes.answer("other") else { Issue.record("it was never asked"); return }
            // the same surfaces are kept once
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["0.mesh", "changes.json"])
        }
    }

    @Test func areNoneWithoutTheFiles() throws {
        try inFolder { folder in
            #expect(ReadyChanges(in: folder) == nil)
            try ReadyChanges.write(["side": [ChangedPart(name: "lid", moves: false, positions: square, rates: [nil, nil])]], to: folder)
            try Data([9, 9, 9]).write(to: folder.appendingPathComponent("0.mesh"))
            guard case .unknown = try #require(ReadyChanges(in: folder)).answer("side") else { Issue.record("a broken file"); return }
        }
    }

    @Test func aLargeMeshIsPackedToo() {
        let many = (0..<30_000).flatMap { n in (0..<9).map { Float((n * 9 + $0) % 100_000) / 8 } }  // more corners than two bytes count
        #expect(PackedMesh.read(PackedMesh.write(many)) == many)
        #expect(PackedMesh.write(square).count < STL.write(square).count)
        #expect(PackedMesh.read(PackedMesh.write([])) == [])
    }
}
