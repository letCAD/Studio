import Foundation

// Copies of a part in a row, four corners or round the middle, as they are typed, and where they go as far as that can be told
// without running the code. The browser page has the same in copy.js
public struct PartPattern: Sendable, Equatable {
    public typealias P = SIMD3<Double>
    public typealias Box = PartStops.Box
    public enum Kind: String, CaseIterable, Sendable { case corners, row, around }
    public struct Place: Sendable, Equatable { public var shift = P(), turn = 0.0 }  // turn: round the model's middle, in radians

    public var kind = Kind.corners
    // as they go in the code: numbers, or formulas such as `width - 10`
    public var width, depth, spacing: String
    public var count = "4"
    public var axis = CopyRequest.Axis.x { didSet { if axis != oldValue { spacing = Self.apart(box, axis) } } }
    private let box: Box, look: CopyAnswer.Look

    // box: of the part; rest: of the others
    public init(_ box: Box, rest: Box?, look: CopyAnswer.Look) {
        // from where the part is, else in the corners of the others
        func between(_ axis: Int) -> String {
            let own = box.size[axis], room = rest.map { ($0.size[axis] - own).rounded(.down) } ?? 0
            return Self.tidy(room > own ? room : Self.up5(own + 10))
        }
        (self.box, self.look) = (box, look)
        (width, depth, spacing) = (look.width ?? between(0), look.depth ?? between(1), Self.apart(box, .x))
    }

    private static func apart(_ box: Box, _ axis: CopyRequest.Axis) -> String { tidy(up5(box.size[axis == .y ? 1 : 0] + 5)) }
    private static func up5(_ value: Double) -> Double { (value / 5).rounded(.up) * 5 }
    private static func tidy(_ value: Double) -> String { numberText((value * 100).rounded() / 100) }

    public var way: CopyRequest.Way {
        switch kind {
        case .corners: .corners(width: width, depth: depth)
        case .row: .row(count: count, spacing: spacing, axis: axis)
        case .around: .around(count: count)
        }
    }

    public var problem: String? {
        guard kind == .around, (0..<2).allSatisfy({ box.low[$0] < -1e-3 && box.high[$0] > 1e-3 }) else { return nil }
        return "It's in the middle, so the copies would be in each other. Move it out first"
    }

    // without the part itself
    public var places: [Place] {
        guard problem == nil else { return [] }
        func number(_ text: String) -> Double? { Double(text.trimmingCharacters(in: .whitespaces)).flatMap { $0.isFinite ? $0 : nil } }
        var all: [Place] = []
        if kind == .corners {
            // now: where the part is, half: where the corners are, from the middle
            func side(_ axis: Int, _ typed: String, _ given: String?) -> (now: Double, half: Double) {
                let at = box.middle[axis], now = given.map { number($0).map { at == 0 ? 0 : (at > 0 ? $0 : -$0) / 2 } ?? at } ?? 0
                return (now, typed == given ? abs(now) : (number(typed) ?? 0) / 2)
            }
            let x = side(0, width, look.width), y = side(1, depth, look.depth)
            guard x.half > 0, y.half > 0 else { return [] }
            all = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { Place(shift: P($0 * x.half - x.now, $1 * y.half - y.now, 0)) }
        } else if let count = number(count).map({ min($0, 200).rounded(.down) }), count >= 2 {
            if kind == .around {
                all = (0..<Int(count)).map { Place(turn: 2 * .pi * Double($0) / count) }
            } else if let spacing = number(spacing), spacing > 0 {
                all = (0..<Int(count)).map { i in
                    let far = (Double(i) - (count - 1) / 2) * spacing
                    return Place(shift: axis == .y ? P(0, far, 0) : P(far, 0, 0))
                }
            }
        }
        return all.filter { abs($0.turn) > 1e-6 || abs($0.shift).max() > 1e-6 }
    }
}

private func abs(_ p: SIMD3<Double>) -> SIMD3<Double> { pointwiseMax(p, -p) }
