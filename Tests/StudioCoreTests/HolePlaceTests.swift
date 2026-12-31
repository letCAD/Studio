import Foundation
import Testing
@testable import StudioCore

@Suite struct HolePlaceTests {
    private let box = PartFaces(corners: boxMesh().corners, sharp: boxMesh().lines)
    // 40 wide, 2 mm walls round a room
    private let hollow: PartFaces = {
        let out = boxMesh(.zero, SIMD3(40, 40, 40)), room = boxMesh(SIMD3(2, 2, 2), SIMD3(38, 38, 38))
        let inside = stride(from: 0, to: room.corners.count, by: 3).flatMap { [room.corners[$0], room.corners[$0 + 2], room.corners[$0 + 1]] }
        return PartFaces(corners: out.corners + inside, sharp: out.lines + room.lines)
    }()
    private func words(_ way: SIMD3<Double>, _ axes: PartAxes) -> String {
        [HoleEdit.Hole.Side.top, .bottom, .front, .back, .left, .right].first { (axes.ways($0).out * way).sum() > 0.999 }.map { ".\($0)" } ?? ".within(x: 1)"
    }

    @Test func onTheFront() throws {
        var place = try HolePlace(box, at: SIMD3(7, 0, 20), triangle: 4, axes: .model, name: "box")
        #expect(place.side == .front && place.near == 0 && place.x == 2 && place.y == 5)
        #expect(place.point(2, 5, 0) == SIMD3(7, 0, 20) && place.point(2, 5, 3) == SIMD3(7, 3, 20))
        #expect(place.origin(.bottom) == (0, -15) && place.origin(.right) == (5, 0))
        place.move(0.3, 5.2, near: 0.5, from: .bottom)
        #expect(place.x == 0 && place.y == 5)
        place.move(-80, 5.3, near: 0.1, from: .center)
        #expect(place.x == -5 && place.y == 5.5)
        let behind = try HolePlace(box, at: SIMD3(7, 20, 20), triangle: 6, axes: .model, name: "box")
        #expect(behind.side == .back && behind.x == -2)
    }

    @Test func howDeep() throws {
        let hole = HoleEdit.Hole(.circle, on: .front, width: 5)
        let solid = try HolePlace(box, at: SIMD3(5, 0, 15), triangle: 4, axes: .model, name: "box")
        #expect(solid.walls(0, 0).map(\.to) == [20])
        #expect(solid.depth(.wall, of: hole, .init()) == .usual && solid.depth(.all, of: hole, .init(hollows: true)) == .all)
        #expect(solid.depth(.mm(3), of: hole, .init()) == .mm(3) && solid.depth(.mm(0), of: hole, .init()) == nil)
        let front = try HolePlace(hollow, at: SIMD3(20, 0, 20), triangle: 4, axes: .model, name: "case")
        #expect(front.walls(0, 0).map(\.from) == [0, 38])
        #expect(front.depth(.wall, of: hole, .init(hollows: true)) == .mm(3))  // the one behind stays whole
        #expect(front.depth(.wall, of: hole, .init(hollow: true, hollows: true)) == .usual)
        // the floor of the room, seen through its open top, would be cut from above
        #expect(throws: ConfigError.self) { try HolePlace(hollow, at: SIMD3(20, 20, 2), triangle: 12, axes: .model, name: "case") }
    }

    @Test func slopedFaces() throws {
        func turned(_ p: SIMD3<Float>) -> SIMD3<Float> { SIMD3(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8, p.z) }
        let (corners, lines) = boxMesh()
        let sharp = lines.map { line in [0, 3].map { turned(SIMD3(line[$0], line[$0 + 1], line[$0 + 2])) }.flatMap { [$0.x, $0.y, $0.z] } }
        let faces = PartFaces(corners: corners.map(turned), sharp: sharp)
        #expect(throws: ConfigError.self) { try HolePlace(faces, at: SIMD3(0, 0, 5), triangle: 4, axes: .model, name: "box") }
        #expect(try HolePlace(faces, at: SIMD3(0, 5, 30), triangle: 2, axes: .model, name: "box").side == .top)
    }

    @Test func aTurnedPart() async throws {
        // a quarter turn round z: its front is on the model's right
        let axes = PartAxes(x: SIMD3(0, 1, 0), y: SIMD3(-1, 0, 0), z: SIMD3(0, 0, 1))
        for mirrors in [false, true] {
            var asked = 0
            let found = try await PartAxes.find(box, mirrors: mirrors) { points in
                asked += 1
                let middle = points[0] - SIMD3(5, 10, 15), far = middle / SIMD3(5, 10, 15)
                return words(SIMD3(abs(far.x) > 0.99 ? far.x : 0, abs(far.y) > 0.99 ? far.y : 0, abs(far.z) > 0.99 ? far.z : 0), axes)
            }
            #expect(found == axes && asked == (mirrors ? 3 : 2))
        }
        #expect(try await PartAxes.find(box, mirrors: false) { _ in ".within(x: 1)" } == nil)
    }

    @Test func outlines() {
        var slot = HoleEdit.Hole(.slot, on: .top, width: 10)
        slot.height = 4
        func size(_ hole: HoleEdit.Hole) -> SIMD2<Double> { hole.outline.reduce(SIMD2()) { pointwiseMax($0, $1) } * 2 }
        #expect(abs(size(slot).x - 10) < 1e-9 && abs(size(slot).y - 4) < 1e-9)
        slot.upright = true
        #expect(abs(size(slot).x - 4) < 1e-9 && abs(size(slot).y - 10) < 1e-9)
        #expect(HoleEdit.Hole(.circle, on: .top, width: 0).outline.isEmpty)
    }

    @Test func asTheServerReadsIt() throws {
        var hole = HoleEdit.Hole(.screw, on: .left, width: 3.4)
        (hole.from, hole.x, hole.screw, hole.depth, hole.variable) = (.bottom, 6, 3, .mm(4), true)
        for depth in [HoleEdit.Hole.Depth.mm(4), .all, .usual] {
            hole.depth = depth
            let read = try JSONDecoder().decode(HoleEdit.Hole.self, from: JSONEncoder().encode(hole))
            #expect(read.depth == depth && read.from == .bottom && read.x == 6 && read.screw == 3 && read.variable && read.height == nil)
        }
    }
}
