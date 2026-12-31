import Foundation
import Testing
@testable import StudioCore

@Suite struct PartStopsTests {
    typealias P = SIMD3<Double>

    // a box as a mesh, its triangles facing out
    private func corners(_ low: P, _ high: P) -> [SIMD3<Float>] {
        (0..<3).flatMap { axis -> [SIMD3<Float>] in
            let (u, v) = ((axis + 1) % 3, (axis + 2) % 3)
            return [low, high].enumerated().flatMap { n, end -> [SIMD3<Float>] in
                func corner(_ a: P, _ b: P) -> SIMD3<Float> { var p = end; (p[u], p[v]) = (a[u], b[v]); return SIMD3<Float>(p) }
                let (a, b, c, d) = (corner(low, low), corner(high, low), corner(high, high), corner(low, high))
                return n == 1 ? [a, b, c, a, c, d] : [a, c, b, a, d, c]
            }
        }
    }
    private func part(_ name: String, _ low: P, _ high: P) -> PartStops.Part { .init(name, corners: corners(low, high)) }

    @Test func stopsAgainstInLineAndCentred() throws {
        let stops = try #require(PartStops(moving: [part("cube", P(0, 0, 0), P(10, 10, 10))], rest: [part("big_box", P(40, -10, 0), P(70, 20, 30))]))
        func go(_ raw: P, _ axes: [Int], freely: Bool = false) -> (by: P, met: [PartStops.Stop]) { stops.settle(raw, now: P(), by: P(), axes: axes, pixel: 0.1, freely: freely) }
        let against = go(P(29.6, 0, 0), [0])
        #expect(against.by == P(30, 0, 0))
        #expect(against.met.map(\.text) == ["against big box"])
        #expect(against.met.first?.frame(stops.box.moved(against.by)) == [P(40, -10, 0), P(40, 20, 0), P(40, 20, 30), P(40, -10, 30)])
        #expect(go(P(0, 0, 20.4), [2]).met.map(\.text) == ["in line with big box"])
        #expect(go(P(0, 0, 9.8), [2]).met.map(\.text) == ["centred on big box"])
        // above it there is nothing to touch
        let past = stops.settle(P(29.8, 0, 0), now: P(), by: P(0, 0, 50), axes: [0], pixel: 0.1, freely: false)
        #expect(past.met.isEmpty && past.by == P(30, 0, 50))
        // round numbers in the code, freely to a tenth
        #expect(stops.settle(P(12.3, 0, 0), now: P(0.2, 0, 0), by: P(), axes: [0], pixel: 0.1, freely: false).by == P(12.3, 0, 0))
        #expect(go(P(29.63, 0, 0), [0], freely: true).by == P(29.6, 0, 0))
        // slid one way, it stays where it was the other way
        #expect(go(P(15, 0.3, 0), [0, 1]).by == P(15, 0, 0))
    }

    @Test func flatSidesInsideAndNothingToMove() {
        // the floor inside a cup, below its rim
        let cup = PartStops.Part("cup", corners: corners(P(-20, -20, 0), P(20, 20, 30)) + corners(P(-18, -18, 2), P(18, 18, 30)).reversed())
        let stops = PartStops(moving: [part("cell", P(-5, -5, 40), P(5, 5, 50))], rest: [cup])!
        let down = stops.settle(P(0, 0, -37.7), now: P(0, 0, 40), by: P(), axes: [2], pixel: 0.1, freely: false)
        #expect(down.by == P(0, 0, -38) && down.met.map(\.text) == ["against cup"])
        #expect(PartStops(moving: [], rest: [cup]) == nil)
    }

    @Test func words() {
        #expect(PartStops.words(P(20, 0, -5.5)) == "20 mm right, 5.5 mm down")
        #expect(PartStops.words(P(0, -3, 0)) == "3 mm to the front")
        #expect(PartStops.words(P()) == "where it was")
    }
}

@Suite struct PartPatternTests {
    typealias P = SIMD3<Double>
    private func close(_ places: [PartPattern.Place], _ shifts: [P]) -> Bool {
        places.count == shifts.count && zip(places, shifts).allSatisfy { a, b in (0..<3).allSatisfy { abs(a.shift[$0] - b[$0]) < 1e-9 } }
    }

    @Test func sizesAndPlaces() {
        let post = PartStops.Box(low: P(-4, -4, 0), high: P(4, 4, 20)), plate = PartStops.Box(low: P(-50, -30, 0), high: P(50, 30, 3))
        var pattern = PartPattern(post, rest: plate, look: .init(width: nil, depth: nil))
        #expect((pattern.width, pattern.depth, pattern.spacing) == ("92", "52", "15"))
        #expect(close(pattern.places, [P(-46, -26, 0), P(46, -26, 0), P(46, 26, 0), P(-46, 26, 0)]))
        pattern.width = "width - 10"  // only the code knows
        #expect(pattern.places.isEmpty)
        pattern.kind = .row
        pattern.count = "3"
        #expect(close(pattern.places, [P(-15, 0, 0), P(15, 0, 0)]))
        (pattern.axis, pattern.spacing) = (.y, "20")
        #expect(close(pattern.places, [P(0, -20, 0), P(0, 20, 0)]))
        pattern.count = "1"
        #expect(pattern.places.isEmpty)
        (pattern.kind, pattern.count) = (.around, "4")
        #expect(pattern.problem != nil && pattern.places.isEmpty)
        #expect(PartPattern(post, rest: nil, look: .init(width: nil, depth: nil)).width == "20")
    }

    @Test func fromWhereThePartIs() {
        let post = PartStops.Box(low: P(16, 6, 0), high: P(24, 14, 20))
        var pattern = PartPattern(post, rest: nil, look: .init(width: "40", depth: "20"))
        #expect(close(pattern.places, [P(-40, -20, 0), P(0, -20, 0), P(-40, 0, 0)]))
        pattern.width = "60"
        #expect(pattern.places.count == 4)
        pattern.kind = .around
        #expect(pattern.problem == nil && pattern.places.count == 3)
    }
}
