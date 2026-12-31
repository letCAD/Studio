import StudioCore
import Testing

// a box round the middle, each face cut in 6 x 6; rate: of the face across an axis, on one side or the other, none when it stays
private func box(_ size: SIMD3<Float>, _ rate: (_ axis: Int, _ side: Int) -> Double?) -> SizeSpots.Shape {
    var corners: [SIMD3<Float>] = [], rates: [Double?] = []
    for axis in 0..<3 {
        for side in [1, -1] {
            guard let rate = rate(axis, side) else { continue }
            for i in 0..<6 {
                for j in 0..<6 {
                    func corner(_ a: Int, _ b: Int) -> SIMD3<Float> {
                        var p = SIMD3<Float>()
                        (p[axis], p[(axis + 1) % 3], p[(axis + 2) % 3]) = (Float(side) / 2, Float(a) / 6 - 0.5, Float(b) / 6 - 0.5)
                        return p * size
                    }
                    let (a, b, c, d) = (corner(i, j), corner(i + 1, j), corner(i + 1, j + 1), corner(i, j + 1))
                    corners += side > 0 ? [a, b, c, a, c, d] : [a, c, b, a, d, c]
                    rates += [rate, rate]
                }
            }
        }
    }
    return SizeSpots.Shape(part: "box", corners: corners, rates: rates)
}

@Suite struct SizeSpotsTests {
    @Test func aWidthGoesFromOneSideToTheOther() throws {
        let cube = box([80, 80, 80]) { _, _ in 0.5 }
        let spots = try #require(SizeSpots.find([[cube]]).first)
        #expect(spots.count == 14 && spots.allSatisfy { $0.part == "box" && $0.rate == 0.5 })
        let span = try #require(SizeSpots.span([cube], spots[0], value: 80))
        #expect(span.both && span.long == 80 && span.feet.count == 4)
    }

    @Test func aHeightStartsWhereItStays() throws {
        let lid = box([80, 80, 40]) { axis, side in axis == 2 && side > 0 ? 1 : nil }
        let spot = try #require(SizeSpots.find([[lid]])[0].first), span = try #require(SizeSpots.span([lid], spot, value: 40))
        #expect(spot.out == [0, 0, 1] && spot.at.z == 20)
        #expect(!span.both && span.feet.allSatisfy { $0.at.z == 20 })
    }

    @Test func anAngleHasNoLength() throws {
        let slow = box([30, 20, 4]) { _, _ in 0.01 }, turned = box([30, 20, 4]) { _, _ in 0.3 }
        #expect(SizeSpots.find([[slow]])[0].allSatisfy { $0.rate == nil })  // too little to pull it by
        let spot = try #require(SizeSpots.find([[turned]])[0].first)
        #expect(SizeSpots.span([turned], spot, value: 45) == nil)
    }

    @Test func surfacesOfItsOwnComeFirst() {
        let all = box([80, 80, 80]) { _, _ in 0.5 }, top = box([80, 80, 80]) { axis, side in axis == 2 && side > 0 ? 1 : nil }
        #expect(SizeSpots.find([[all], [top]])[0].first?.out != [0, 0, 1])
    }

    @Test func namesDontCoverEachOther() {
        #expect(SizeSpots.spread([10, 12, 100], height: 28, top: 14, bottom: 200) == [14, 42, 100])
        #expect(SizeSpots.spread([500, 600], height: 28, top: 14, bottom: 300) == [272, 300])
    }
}
