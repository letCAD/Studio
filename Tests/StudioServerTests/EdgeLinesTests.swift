import Foundation
import Testing
import OCCTSwift
import StudioCore
@testable import StudioServer

@Suite struct EdgeLinesTests {
    private func lines(_ shape: Shape) throws -> EdgeLines {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("edges-\(UUID().uuidString).stl")
        defer { try? FileManager.default.removeItem(at: file) }
        try Exporter.writeSTL(shape: shape, to: file, deflection: 0.02)
        return EdgeLines(shape, deflection: 0.02)
    }
    private func box() throws -> Shape { try #require(Shape.box(origin: SIMD3(0, 0, 0), width: 10, height: 6, depth: 4)) }

    @Test func aBoxHasItsTwelveEdges() throws {
        let found = try lines(box())
        #expect(found.sharp.count == 12)
        #expect(found.sharp.allSatisfy { $0.count == 6 })
        #expect(found.smooth.isEmpty)
    }

    // two circles: not the line up its side where the surface closes, nor the mesh's facets
    @Test func aCylinderHasOnlyItsRims() throws {
        let found = try lines(#require(Shape.cylinder(radius: 5, height: 8)))
        #expect(found.sharp.count == 2)
        #expect(found.smooth.isEmpty)
        for rim in found.sharp {
            #expect(rim.count > 30)
            for i in stride(from: 0, to: rim.count, by: 3) { #expect(abs(hypot(rim[i], rim[i + 1]) - 5) < 1e-3) }
        }
    }

    @Test func aFilletsBordersAreSmooth() throws {
        let found = try lines(#require(box().filleted(radius: 1)))
        #expect(found.sharp.isEmpty)
        #expect(!found.smooth.isEmpty)
    }

    @Test func aMovedShapesEdgesMoveWithIt() throws {
        let found = try lines(#require(box().translated(by: SIMD3(100, 0, 0))))
        #expect(found.sharp.count == 12)
        #expect(found.sharp.allSatisfy { $0[0] >= 99.999 })
    }

    // 8° is far under what the triangles' angles can tell from a round surface
    @Test func aShallowEdgeIsStillSharp() throws {
        let wedge = try #require(Shape.box(origin: SIMD3(0, 0, 4), width: 10, height: 6, depth: 4)?.rotated(axis: SIMD3(0, 1, 0), angle: 8 * .pi / 180))
        let found = try lines(#require(box().subtracting(wedge)))
        #expect(found.smooth.isEmpty)
        #expect(found.sharp.count >= 12)
    }

    @Test func buildsWriteThemBesideTheMeshes() throws {
        struct One: Design {
            static var parameters: [Parameter<One>] { [] }
            func assemble(draft: Bool, only: Set<String>?) throws -> Assembly {
                func box(_ x: Double) throws -> Shape { try #require(Shape.box(origin: SIMD3(x, 0, 0), width: 10, height: 6, depth: 4)) }
                return Assembly(parts: [("lid", try box(0))], references: [("board", try box(60))], clashes: [], notes: [], info: [], anchors: nil)
            }
        }
        for draft in [true, false] {
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-edges-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: out) }
            let report = try build(One(), config: JSONDecoder().decode(Config.self, from: Data("{}".utf8)), into: out, draft: draft)
            #expect((report.parts + report.references).map(\.edges) == ["edges/lid.json", "edges/reference/board.json"])
            for file in ["edges/lid.json", "edges/reference/board.json"] {
                let read = try JSONDecoder().decode(EdgeLines.self, from: Data(contentsOf: out.appendingPathComponent(file)))
                #expect(read.sharp.count == 12)
            }
        }
    }
}
