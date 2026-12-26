import Foundation
import MeshFit
import Testing

// boxes and tubes as triangles, nine numbers each
private func box(_ low: SIMD3<Float>, _ size: SIMD3<Float>) -> [Float] {
    let p = (0..<8).map { i in low + size * SIMD3(i & 1 == 0 ? 0 : 1, i & 2 == 0 ? 0 : 1, i & 4 == 0 ? 0 : 1) }
    return [(0, 2, 3), (0, 3, 1), (4, 5, 7), (4, 7, 6), (0, 1, 5), (0, 5, 4), (2, 6, 7), (2, 7, 3), (0, 4, 6), (0, 6, 2), (1, 3, 7), (1, 7, 5)]
        .flatMap { [p[$0.0], p[$0.1], p[$0.2]] }.flatMap { [$0.x, $0.y, $0.z] }
}

// around z, with a hole through it unless inner is 0
private func tube(_ inner: Float, _ outer: Float, z: ClosedRange<Float> = 0...10, sides: Int, turned: Float = 0) -> [Float] {
    func at(_ r: Float, _ n: Int, _ z: Float) -> SIMD3<Float> {
        let angle = (Float(n % sides) + turned) / Float(sides) * 2 * .pi
        return SIMD3(r * cos(angle), r * sin(angle), z)
    }
    let (low, high) = (z.lowerBound, z.upperBound)
    return (0..<sides).flatMap { n -> [SIMD3<Float>] in
        let quads = [(at(outer, n, low), at(outer, n + 1, low), at(outer, n + 1, high), at(outer, n, high)),
                     (at(inner, n + 1, low), at(inner, n, low), at(inner, n, high), at(inner, n + 1, high)),
                     (at(inner, n, high), at(outer, n, high), at(outer, n + 1, high), at(inner, n + 1, high)),
                     (at(outer, n, low), at(inner, n, low), at(inner, n + 1, low), at(outer, n + 1, low))]
        return quads.flatMap { [$0.0, $0.1, $0.2, $0.0, $0.2, $0.3] }
    }.flatMap { [$0.x, $0.y, $0.z] }
}

private func fit(_ a: [Float], _ b: [Float], within reach: Double = 1) -> MeshFit? {
    let one = MeshFit(PartMesh(a), PartMesh(b), within: reach, tolerance: 0.04), other = MeshFit(PartMesh(b), PartMesh(a), within: reach, tolerance: 0.04)
    #expect(one?.kind == other?.kind && abs((one?.distance ?? 0) - (other?.distance ?? 0)) < 1e-6 && abs((one?.depth ?? 0) - (other?.depth ?? 0)) < 1e-6, "the same either way round")
    return one
}

@Suite struct MeshFitTests {
    @Test func aGapIsMeasuredBetweenTheNearestPoints() throws {
        let found = try #require(fit(box(.zero, [10, 10, 10]), box([10.3, 2, 2], [5, 5, 5])))
        #expect(found.kind == .gap)
        #expect(abs(found.distance - 0.3) < 1e-5)
        #expect(abs(found.points.0.x - 10) < 1e-5 && abs(found.points.1.x - 10.3) < 1e-5)
    }

    @Test func partsFurtherThanAskedAreLeftOut() {
        #expect(fit(box(.zero, [10, 10, 10]), box([11.5, 0, 0], [5, 5, 5])) == nil)
        #expect(fit(box(.zero, [10, 10, 10]), box([10.9, 10.9, 0], [5, 5, 5])) == nil, "1.27 mm apart, though 0.9 along each axis")
    }

    @Test func facesOnEachOtherTouch() throws {
        #expect(fit(box(.zero, [10, 10, 10]), box([10, 0, 0], [5, 10, 10]))?.kind == .touch)
        #expect(fit(box(.zero, [10, 10, 10]), box([10, 2, 3], [5, 5, 5]))?.kind == .touch)
        #expect(fit(box(.zero, [10, 10, 10]), box([10, 10, 10], [5, 5, 5]))?.kind == .touch, "at a corner")
    }

    @Test func anOverlapSaysHowDeepItIs() throws {
        let found = try #require(fit(box(.zero, [10, 10, 10]), box([9.7, 2, 2], [5, 5, 5])))
        #expect(found.kind == .overlap)
        #expect(found.distance == 0)
        #expect(abs(found.depth - 0.3) < 1e-5)
    }

    // no corner of either is inside the other
    @Test func barsThatCrossOverlap() throws {
        let found = try #require(fit(box([-10, -1, -1], [20, 2, 2]), box([-1.1, -10, -0.9], [2.2, 20, 1.8])))
        #expect(found.kind == .overlap)
        #expect(found.depth > 0.1)
    }

    // their surfaces are 3 mm apart
    @Test func aPartInsideAnotherOverlaps() throws {
        let found = try #require(fit(box(.zero, [10, 10, 10]), box([3, 3, 3], [4, 4, 4])))
        #expect(found.kind == .overlap)
        #expect(abs(found.depth - 3) < 1e-5)
        #expect(fit(box([50, 0, 0], [1, 1, 1]) + box([3, 3, 3], [4, 4, 4]), box(.zero, [10, 10, 10]))?.kind == .overlap, "one of its two bodies")
    }

    @Test func aPinInAHoleIsNotInside() throws {
        let found = try #require(fit(tube(5, 8, sides: 90), tube(0, 4.8, sides: 90)))
        #expect(found.kind == .gap)
        #expect(abs(found.distance - 0.2) < 0.02)
        #expect(fit(tube(5, 8, sides: 90), tube(0, 3, z: 2...8, sides: 90)) == nil)
    }

    // the flats of one mesh are inside the corners of the other, by 0.003 mm here: the round parts only touch
    @Test func roundPartsOfTheSameSizeTouch() {
        #expect(fit(tube(5, 8, sides: 90), tube(0, 5, sides: 90, turned: 0.5))?.kind == .touch)
        #expect(fit(tube(5, 8, sides: 90), tube(0, 5.2, sides: 90, turned: 0.5))?.kind == .overlap)
    }

    @Test func aPartWithoutTrianglesFitsNothing() {
        #expect(fit([], box(.zero, [1, 1, 1])) == nil)
    }
}
