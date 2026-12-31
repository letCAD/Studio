import Testing
@testable import StudioCore

@Suite struct PartFacesTests {
    // a box of 10 x 20 x 30 with its 12 edges; `step`: its top half is narrower, so the front has two faces
    private func box(_ low: SIMD3<Float> = .zero, _ high: SIMD3<Float> = SIMD3(10, 20, 30)) -> (corners: [SIMD3<Float>], lines: [[Float]]) {
        func at(_ i: Int) -> SIMD3<Float> { SIMD3(i & 1 > 0 ? high.x : low.x, i & 2 > 0 ? high.y : low.y, i & 4 > 0 ? high.z : low.z) }
        let quads = [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]  // bottom, top, front, back, left, right
        let lines = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        return (quads.flatMap { q in [q[0], q[1], q[2], q[0], q[2], q[3]].map(at) }, lines.map { a, b in [a, b].map(at).flatMap { [$0.x, $0.y, $0.z] } })
    }

    @Test func linesOfAFace() {
        let (corners, lines) = box(), faces = PartFaces(corners: corners, sharp: lines)
        #expect(faces.face(2).triangles.sorted() == [2, 3] && faces.face(3).lines == [2, 3, 6, 7])
        #expect(faces.lines(at: SIMD3(5, 10, 30), triangle: 2, reach: 1) == [2, 3, 6, 7])
        #expect(faces.lines(at: SIMD3(5, 0.4, 30), triangle: 2, reach: 1) == [2])
        #expect(faces.middle(ofLine: 2) == SIMD3(5, 0, 30))
        // a line between smooth faces isn't one to click, and doesn't join them
        let smooth = PartFaces(corners: corners, sharp: Array(lines.dropFirst(3)), smooth: Array(lines.prefix(3)))
        #expect(smooth.face(2).triangles.count == 2 && smooth.face(2).lines == [0, 3, 4])
    }

    @Test func sidesToLeaveOpen() throws {
        let (corners, lines) = box(), faces = PartFaces(corners: corners, sharp: lines)
        let top = try #require(faces.side(2)), front = try #require(faces.side(4))
        #expect(top.triangles == [2, 3] && top.normal == SIMD3(0, 0, 1) && top.points.count == 1 && top.points[0].z == 30)
        #expect(front.normal == SIMD3(0, -1, 0))
        #expect(faces.thickest(open: []) == 5 && faces.thickest(open: [top]) == 5)
        #expect(faces.thickest(open: [faces.side(8)!, faces.side(10)!]) == 10)  // left and right: front to back is next
        // a lower box beside it: its top isn't the outside one, its bottom is in the same side
        let low = box(SIMD3(20, 0, 0), SIMD3(30, 20, 10)), both = PartFaces(corners: corners + low.corners, sharp: lines + low.lines)
        #expect(both.side(14) == nil && both.side(0)?.points.count == 2)
    }

    @Test func wordsForOpenSides() {
        #expect(PartFaces.open([".top"]) == ".top")
        #expect(PartFaces.open([".right", ".top"]) == "[.top, .right]")
        #expect(PartFaces.open([".top", ".at(3)"]) == nil && PartFaces.open([]) == nil)
    }
}
