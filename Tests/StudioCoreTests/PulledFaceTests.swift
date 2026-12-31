import Foundation
import Testing
@testable import StudioCore

@Suite struct PulledFaceTests {
    typealias P = SIMD3<Double>
    typealias Q = SIMD2<Double>
    private let box = PartFaces(corners: boxMesh().corners, sharp: boxMesh().lines)

    private func arc(_ middle: Q, _ r: Double, from: Double, to: Double, _ n: Int) -> [Q] {
        (0...n).map { i in let a = (from + (to - from) * Double(i) / Double(n)) * .pi / 180; return middle + Q(cos(a), sin(a)) * r }
    }
    private func code(_ loop: [Q]) throws -> String? {
        try FaceOutline.shape(loop).map { shape in
            let call = try PushPullEdit.call(.init(by: 1, on: .top, shape: shape))
            return String(call.dropFirst(".extrude(on: .top, h: 1) { ".count).dropLast(2))
        }
    }

    @Test func outlinesInWords() throws {
        #expect(try code([Q(0, 0), Q(20, 0), Q(20, 10), Q(0, 10)]) == "Rectangle(20, 10).at(x: 10, y: 5)")
        #expect(try code(Array(arc(Q(3, 0), 6.2501, from: 0, to: 360, 48).dropLast())) == "Circle(d: 12.5).at(x: 3)")
        #expect(try code(arc(Q(0, 4), 3, from: 0, to: 180, 12) + arc(Q(0, -4), 3, from: 180, to: 360, 12)) == "Slot(14, 6).rotated(90)")
        let corners = [(Q(7, 2), 0.0), (Q(-7, 2), 90), (Q(-7, -2), 180), (Q(7, -2), 270)]
        #expect(try code(corners.flatMap { arc($0.0, 3, from: $0.1, to: $0.1 + 90, 6) }) == "Rectangle(20, 10).fillet(3)")
        #expect(try code([Q(0, 0), Q(10, 0), Q(5, 8.5)]) == "Outline([[0, 0], [10, 0], [5, 8.5]])")
        // one corner of it is round
        #expect(try code([Q(0, 0), Q(20, 0)] + arc(Q(16, 6), 4, from: 0, to: 90, 6) + [Q(0, 10)])?.contains("([20, 10], r: 4)") == true)
        // half a circle
        #expect(try code(arc(Q(0, 0), 10, from: 0, to: 180, 24)) == "Outline(from: [10, 0], .arc(through: [0, 10], to: [-10, 0]))")
        let egg = (0..<40).map { i in let a = Double(i) * .pi / 20; return Q(20 * cos(a), 8 * sin(a)) }
        #expect(try code(egg) == nil)
    }

    @Test func aFaceOfABox() throws {
        let face = PulledFace(box, part: "box", at: P(7, 0, 20), triangle: 4)
        #expect(face.isFlat && face.out == P(0, -1, 0) && face.at == P(5, 0, 15) && face.deep == 20 && face.area == 300 && face.rim.count == 4)
        var alone = try face.alone(box, triangle: 4, axes: .model)
        alone.by = 2
        #expect(try PushPullEdit.call(alone) == ".extrude(on: .front, h: 2) { Rectangle(10, 30) }")
        // its code calls that side the right one
        alone = try face.alone(box, triangle: 4, axes: .init(x: P(0, -1, 0), y: P(1, 0, 0), z: P(0, 0, 1)))
        alone.by = -2
        #expect(try PushPullEdit.call(alone) == ".cut(on: .right, depth: 2) { Rectangle(10, 30) }")
        // the same one on the part when it is longer
        let longer = boxMesh(SIMD3(0, -4, 0))
        #expect(PulledFace.triangle(of: PartFaces(corners: longer.corners, sharp: longer.lines), at: P(5, -4, 15), out: face.out) == 4)
        #expect(PulledFace.triangle(of: box, at: P(5, -4, 15), out: face.out) == nil)
    }

    @Test func aFaceTheRuleTakes() throws {
        // two boxes beside each other, the first one lower: its top is the lowest of the two
        let low = boxMesh(), high = boxMesh(SIMD3(30, 0, 0), SIMD3(60, 20, 40))
        let both = PartFaces(corners: low.corners + high.corners, sharp: low.lines + high.lines)
        func call(_ triangle: Int, _ at: P) throws -> String {
            var face = try PulledFace(both, part: "both", at: at, triangle: triangle).alone(both, triangle: triangle, axes: .model)
            face.by = 1
            return try PushPullEdit.call(face)
        }
        #expect(try call(2, P(5, 5, 30)) == ".extrude(onFace: .facing(.top).at(.bottom), h: 1) { Rectangle(10, 20) }")
        #expect(try call(14, P(40, 5, 40)) == ".extrude(on: .top, h: 1) { Rectangle(30, 20).at(x: 15) }")
        // in the middle of three, as high as one and smaller than the other
        let left = boxMesh(SIMD3(-9, 0, 5), SIMD3(-2, 20, 30))
        let more = PartFaces(corners: low.corners + high.corners + left.corners, sharp: low.lines + high.lines + left.lines)
        #expect(throws: ConfigError.self) { try PulledFace(more, part: "more", at: P(5, 5, 30), triangle: 2).alone(more, triangle: 2, axes: .model) }
    }

    @Test func howFarANumberMovesIt() {
        let corners = boxMesh().corners, face = PulledFace(box, part: "box", at: P(7, 0, 20), triangle: 4)
        let front = Array(corners[12..<18]), top = Array(corners[6..<12])
        #expect(face.rate([.init(part: "box", corners: front + top, rates: [0.5, 0.5, 1, 1])]) == 0.5)
        #expect(face.rate([.init(part: "box", corners: top, rates: [1, 1])]) == nil)  // another face
        #expect(face.rate([.init(part: "lid", corners: front, rates: [1, 1])]) == nil)
        #expect(face.rate([.init(part: "box", corners: front, rates: [0.05, nil])]) == nil)
        #expect(PulledFace.area([.init(part: "box", corners: front, rates: []), .init(part: "lid", corners: top, rates: [])]) == 500)
    }
}
