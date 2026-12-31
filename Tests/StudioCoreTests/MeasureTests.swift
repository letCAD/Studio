import Foundation
import Testing
@testable import StudioCore

@Suite struct MeasureTests {
    typealias P = SIMD3<Double>

    // a box, each side of two triangles, its edges in the order x, y, z
    func box(_ low: P, _ high: P, _ name: String = "box", moved: P = P()) -> MeasuredPart {
        func corner(_ i: Int) -> P { P(i & 1 == 0 ? low.x : high.x, i & 2 == 0 ? low.y : high.y, i & 4 == 0 ? low.z : high.z) }
        let sides = [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]
        let corners = sides.flatMap { [$0[0], $0[1], $0[2], $0[0], $0[2], $0[3]].map(corner) }.map(SIMD3<Float>.init)
        let edges = [1, 2, 4].flatMap { bit in (0..<8).filter { $0 & bit == 0 }.map { [corner($0), corner($0 | bit)] } }
        let lines = edges.map { $0.flatMap { [Float($0.x), Float($0.y), Float($0.z)] } }
        return MeasuredPart(name, PartFaces(corners: corners, sharp: lines), lines: lines, moved: moved)
    }
    func arc(_ center: P, _ radius: Double, _ turn: Double = 2 * .pi, _ steps: Int = 32) -> [P] {
        (0...steps).map { let a = turn * Double($0) / Double(steps); return center + P(cos(a), sin(a), 0) * radius }
    }
    // the round side of a cylinder along z, and its two rims
    func round(_ center: P, _ radius: Double, _ height: Double, _ turn: Double = 2 * .pi) -> MeasureShape {
        let low = arc(center, radius, turn), high = low.map { $0 + P(0, 0, height) }
        return band(low, high)
    }
    func band(_ low: [P], _ high: [P]) -> MeasureShape {
        let corners: [[P]] = (0..<32).map { [low[$0], low[$0 + 1], high[$0 + 1], low[$0], high[$0 + 1], high[$0]] }
        return .face(corners.flatMap { $0 }, lines: [.edge(low), .edge(high)])
    }

    @Test func edges() {
        let line = MeasureShape.edge([P(0, 0, 0), P(1, 0, 0), P(3, 0, 0)])
        #expect(line.kind == .line); #expect(line.length == 3); #expect(line.points.count == 2)
        let circle = MeasureShape.edge(arc(P(1, 2, 3), 5))
        #expect(circle.kind == .circle); #expect(circle.whole)
        #expect(abs(circle.radius - 5) < 1e-6); #expect(abs(circle.length - (10 * .pi)) < 1e-6)
        #expect(abs(MeasureShape.distance(circle.center, P(1, 2, 3)) - 0) < 1e-6)
        let quarter = MeasureShape.edge(arc(P(), 2, .pi / 2, 6))
        #expect(quarter.kind == .circle); #expect(abs(quarter.sweep - (.pi / 2)) < 1e-6); #expect(!quarter.whole)
        let wave = MeasureShape.edge((0...10).map { P(Double($0), sin(Double($0)), 0) })
        #expect(wave.kind == .curve); #expect(wave.rough)
    }

    @Test func faces() {
        let top = box(P(), P(10, 20, 5)).face(2).shape
        #expect(top.kind == .flat); #expect(abs(top.area - 200) < 1e-6); #expect(top.rim.count == 4); #expect(!top.roughArea)
        let wall = round(P(), 4, 10)
        #expect(wall.kind == .cylinder); #expect(abs(wall.radius - 4) < 1e-6); #expect(abs(wall.height - 10) < 1e-6)
        #expect(abs(wall.sweep - (2 * .pi)) < 1e-6); #expect(wall.rim == [0, 1])
        #expect(abs(round(P(), 4, 10, .pi / 2).sweep - (.pi / 2)) < 0.01)
        func ball(_ i: Int, _ j: Int) -> P { let a = Double(i) * .pi / 8, b = Double(j) * .pi / 8; return P(sin(a) * cos(b), sin(a) * sin(b), cos(a)) * 3 + P(1, 1, 1) }
        var corners: [P] = []
        for i in 1..<7 { for j in 0..<16 { corners += [ball(i, j), ball(i + 1, j), ball(i + 1, j + 1), ball(i, j), ball(i + 1, j + 1), ball(i, j + 1)] } }
        let sphere = MeasureShape.face(corners, lines: [])
        #expect(sphere.kind == .sphere); #expect(abs(sphere.radius - 3) < 1e-6)
    }

    @Test func cone() {
        #expect(band(arc(P(), 5), arc(P(0, 0, 4), 2)).kind == .face)
    }

    @Test func between() {
        let a = box(P(), P(10, 10, 10), "a"), b = box(P(), P(10, 10, 10), "b", moved: P(13, 0, 0))
        let sides = Measured(a.face(10), b.face(8))
        #expect([sides.what, sides.text] == ["Distance", "3 mm"]); #expect(sides.rows == []); #expect(sides.beyond.compactMap { $0?.at }.count == 0)
        let corner = Measured(a.edge(0))
        #expect([corner.what, corner.text] == ["Length", "10 mm"])
        let square = Measured(a.face(0), a.face(4))
        #expect([square.what, square.text] == ["Angle", "90°"]); #expect(square.ends.count == 1)
        #expect(Measured(a.corner(0, 0), a.corner(0, 2)).text == "10 mm")
        let far = Measured(a.corner(0, 0), b.free(P(0, 4, 0)))
        #expect(far.text == "13.601 mm"); #expect(far.rows.map(\.value) == ["13 mm", "4 mm", "0 mm"])
        #expect(Measured(a.corner(0, 0), a.edge(0)).text == "Touching")
        #expect(Measured(a.corner(0, 1)).text == "5, 0, 0")
        // a point beside a face is measured to its plane, and says how near the face itself is
        let beside = Measured(a.free(P(20, 5, 14)), a.face(2))
        #expect(beside.text == "4 mm"); #expect(beside.rows.first == .init(name: "Nearest", value: "10.77 mm")); #expect(beside.beyond.last??.at == P(10, 5, 10))
    }

    @Test func round() {
        let a = round(P(), 4, 10), b = round(P(20, 0, 0), 3, 10), m = a.between(b)
        #expect(m.says == .centres); #expect(abs(m.value - 20) < 1e-6); #expect(abs((m.near?.far ?? 0) - 13) < 1e-4)
        let ring = MeasureShape.edge(arc(P(0, 0, 0), 2)).between(.edge(arc(P(0, 0, 0), 5)))
        #expect(ring.same); #expect(ring.says == .nearest); #expect(abs(ring.value - 3) < 1e-6)
        #expect(a.between(.point(P(10, 0, 5))).says == .centre)
        #expect(abs(a.gap(.point(P(10, 1, 5))).far - (101.0.squareRoot() - 4)) < 1e-6)  // of the exact shape, between two corners of the mesh
    }

    @Test func pick() {
        let a = box(P(), P(10, 10, 10), "a"), screen: (P) -> P = { P($0.x * 10, $0.y * 10, 1) }  // from above
        func pick(_ x: Double, _ y: Double) -> MeasuredPart.Place? { MeasuredPart.pick(CGPoint(x: x, y: y), [(a, P())], screen: screen) { $0.z > 9 }?.place }
        #expect(pick(2, 1) == .corner(line: 2, end: 0))
        #expect(pick(50, 3) == .corner(line: 2, end: 1))
        #expect(pick(30, 3) == .edge(2))
        #expect(pick(30, 30) == nil)
    }

    @Test func again() {
        let was = box(P(), P(10, 10, 10)), now = box(P(), P(12, 10, 10))
        #expect(now.again(was.edge(0), was: was)?.shape.length == 12)
        #expect(abs((now.again(was.face(2), was: was)?.shape.area ?? 0) - 120) < 1e-6)
        #expect(now.again(was.corner(0, 2), was: was)?.shape.points == [P(12, 0, 0)])
        #expect(now.again(was.free(P()), was: was) == nil)
    }

    @Test func numbers() {
        #expect([1.23456, 2, 0.5, 1.2301].map { Measured.mm($0) } == ["1.235", "2", "0.5", "1.23"])
        #expect(Measured.mm(1.23456, true) == "≈ 1.23")
        #expect([45.01, 33.333].map(Measured.angle) == ["45°", "33.33°"])
    }
}
