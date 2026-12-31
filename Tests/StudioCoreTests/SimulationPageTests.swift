import Foundation
import Testing
@testable import StudioCore

@Suite struct SimulationPageTests {
    typealias P = SIMD3<Double>
    let box = (low: P(0, 0, 0), high: P(10, 20, 30))
    func place(_ point: P, _ normal: P, radius: Double? = nil) -> SimulationPlace { SimulationPlace(at: point, facing: normal, in: box, radius: radius) }

    // two triangles for each side of the box
    var corners: [SIMD3<Float>] {
        func p(_ i: Int) -> SIMD3<Float> { SIMD3(i & 1 == 0 ? 0 : 10, i & 2 == 0 ? 0 : 20, i & 4 == 0 ? 0 : 30) }
        return [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]].flatMap { [p($0[0]), p($0[1]), p($0[2]), p($0[0]), p($0[2]), p($0[3])] }
    }

    @Test func aTestIsNamedAfterWhatHappensInIt() {
        var file = SimulationFile()
        #expect(file.add("inner_cup", id: "a") == "a")
        #expect(file.tests[0].title == "Inner cup" && file.tests[0].name == "Test 1")
        #expect(file.add("lid", id: "b") == "a", "one begun and left is gone on with")
        #expect(file.tests[0].part == "lid")
        file.tests[0].presses = [SimulationPress(at: place(P(0, 10, 15), P(-1, 0, 0), radius: 3), opposite: place(P(10, 10, 15), P(1, 0, 0), radius: 3), force: 100)]
        #expect(file.tests[0].title == "Lid, pinched at 100 N")
        #expect(file.tests[0].lacks(material: false) == "Choose what it is made of" && file.tests[0].lacks(material: true) == nil)
        file.tests[0].presses.append(SimulationPress(at: place(P(5, 10, 30), P(0, 0, 1)), force: 2.5))
        #expect(file.tests[0].title == "Lid, pinched at 100 N and pushed at 2.5 N")
        #expect(file.tests[0].lacks(material: true) == "Needs a face that is held")
        file.duplicate("a", as: "c")
        #expect(file.tests.map(\.name) == ["Test 1", "Test 2"] && file.tests[1].id == "c")
        file.tests[1].name = "By hand"
        #expect(file.tests[1].title == "By hand")
    }

    @Test func optionsSayWhatWasChanged() {
        var test = SimulationTest(id: "a", name: "", part: "lid", held: [], presses: [SimulationPress(at: place(P(5, 5, 30), P(0, 0, 1), radius: 3), force: 10)])
        #expect(test.inEffect(nil).isEmpty)
        test.presses[0].at.radius = 5
        test.presses[0].direction = [0, 0, -1]
        (test.limit, test.clear, test.supports) = (0.5, "battery_pack", ["box": .glued, "screw": .out])
        #expect(test.inEffect(nil) == ["10 mm wide", "pushed down, −Z", "box glued", "screw left out", "moves at most 0.5 mm", "must not reach the battery pack"])
    }

    @Test func neitherANameNorANotedSizeMakesAResultOld() {
        let test = SimulationTest(id: "a", name: "Test 1", part: "lid", held: [place(P(5, 5, 0), P(0, 0, -1))], presses: [])
        var other = test, result = SimulationResult()
        other.name = "Lid"
        result.held = [.init(point: [5, 5, 0], area: 200.00049, moved: 0, triangles: [])]
        other.note(result)
        #expect(other.held[0].area == 200 && other != test && other.asked == test.asked)
        other.limit = 1
        #expect(other.asked != test.asked)
    }

    @Test func theOtherSideIsStraightThrough() throws {
        let other = try #require(place(P(0, 5, 7), P(-1, 0, 0), radius: 3).opposite(corners))
        #expect(other.point == [10, 5, 7] && other.normal == [1, 0, 0] && other.radius == 3 && other.box == [[0, 0, 0], [10, 20, 30]])
        // nearly along an axis is along it
        #expect(place(P(0, 5, 7), P(-0.99, 0.1, 0.1)).opposite(corners)?.point == [10, 5, 7])
        #expect(place(P(20, 5, 7), P(-1, 0, 0)).opposite(corners) == nil)
    }

    @Test func aPlaceFollowsAPartThatGrows() {
        #expect(place(P(10, 5, 15), P(1, 0, 0)).now(in: (P(0, 0, 0), P(20, 20, 60))) == P(20, 5, 30))
        #expect(place(P(10, 5, 15), P(1, 0, 0)).now(in: nil) == P(10, 5, 15))
    }

    @Test func aPlaceIsPickedAgainByItsName() {
        var test = SimulationTest(id: "a", name: "", part: "lid", held: [], presses: [SimulationPress(at: place(P(), P(0, 0, 1)), opposite: place(P(), P(0, 0, -1)), force: 1)])
        test[place: "opposite 0"] = place(P(1, 2, 3), P(1, 0, 0))
        test[place: "held 0"] = place(P(1, 2, 3), P(1, 0, 0))  // there is none
        #expect(test.presses[0].opposite?.point == [1, 2, 3] && test[place: "press 0"]?.point == [0, 0, 0] && test.held.isEmpty && test[place: "press 1"] == nil)
    }

    @Test func theOutcomeInWords() {
        var test = SimulationTest(id: "a", name: "", part: "lid", held: [], presses: []), result = SimulationResult()
        (result.most, result.worst) = (.init(value: 0.0123, point: [0, 0, 0]), .init(value: 60, point: [0, 0, 0]))
        #expect(result.verdict(test, strength: 100) == (.plain, "Moves 0.012 mm"))
        #expect(result.verdict(test, strength: 50) == (.plain, "Moves 0.012 mm, but would crack first"))
        (test.limit, result.passed, result.room) = (1, true, .init(part: "battery_pack", left: 1.234))
        #expect(result.verdict(test, strength: nil) == (.met, "Moves 0.012 mm, 1.23 mm left to the battery pack"))
        #expect(result.sureness(isRunning: true) == (.plain, "A first, rough answer"))
        result.change = 0.021
        #expect(result.sureness(isRunning: true) == (.plain, "3% from the answer before"))
        #expect(result.sureness(isRunning: false) == (.unsure, "Not settled: 3% from the answer before"))
        result.settled = true
        #expect(result.sureness(isRunning: false) == (.met, "Settled within 3%"))
        result.error = "Stopped"
        #expect(result.verdict(test, strength: nil) == (.bad, "Stopped"))
    }

    @Test func figuresAreShort() {
        #expect([0, 0.0004, 0.0567, 1.239, 12].map(SimulationWords.mm) == ["0 mm", "under 0.001 mm", "0.057 mm", "1.24 mm", "12 mm"])
        #expect(SimulationWords.mpa(0.126) == "0.13 MPa" && SimulationWords.mpa(23.4, of: 45) == "23 of 45 MPa")
        #expect(SimulationWords.newtons(5.26) == "5.3 N, 0.5 kg")
    }
}
