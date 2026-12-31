import Foundation
import Testing
@testable import StudioCore

@Suite struct LiftOrderTests {
    typealias P = SIMD3<Float>

    private func block(_ low: P, _ high: P) -> [P] {
        func corner(_ i: Int) -> P { P(i & 1 == 0 ? low.x : high.x, i & 2 == 0 ? low.y : high.y, i & 4 == 0 ? low.z : high.z) }
        let sides = [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]
        return sides.flatMap { [$0[0], $0[1], $0[2], $0[0], $0[2], $0[3]] }.map(corner)
    }
    // open at the top
    private var tray: [P] {
        block(P(0, 0, 0), P(40, 40, 2)) + block(P(0, 0, 2), P(2, 40, 20)) + block(P(38, 0, 2), P(40, 40, 20)) + block(P(2, 0, 2), P(38, 2, 20)) + block(P(2, 38, 2), P(38, 40, 20))
    }

    @Test func upInOrder() {
        let up = LiftOrder.apart([block(P(0, 0, 20), P(40, 40, 22)), tray, block(P(5, 5, 2), P(35, 35, 15)), block(P(3, 3, 19), P(5, 5, 24))])  // a lid, its box, what is in it, a screw
        #expect(up[1] == .zero && up.allSatisfy { $0.x == 0 && $0.y == 0 })
        #expect(up[2].z + 2 > 20 && up[0].z + 20 > up[2].z + 15 && up[3].z + 19 > up[0].z + 22)  // each is above the one before
    }

    @Test func besideEachOther() {
        let out = LiftOrder.apart([block(P(0, 0, 0), P(10, 10, 10)), block(P(20, 0, 0), P(30, 10, 10))])
        #expect(out == [SIMD3(-6, 0, 0), SIMD3(6, 0, 0)])
        #expect(LiftOrder.apart([]) == [])
        #expect(LiftOrder.apart([tray]) == [.zero])
    }
}
