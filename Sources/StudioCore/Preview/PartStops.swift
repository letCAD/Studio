import Foundation

// A part dragged along the model, with those inside it: it stops where it touches another part, or is in line or in the middle
// with it, and at round numbers. The browser page has the same in move.js
public struct PartStops: Sendable {
    public typealias P = SIMD3<Double>

    public struct Box: Sendable, Equatable {
        public var low, high: P
        public init(low: P, high: P) { (self.low, self.high) = (low, high) }
        public var middle: P { (low + high) / 2 }
        public var size: P { high - low }
        public func moved(_ by: P) -> Box { Box(low: low + by, high: high + by) }
        public func with(_ other: Box) -> Box { Box(low: pointwiseMin(low, other.low), high: pointwiseMax(high, other.high)) }
        public static func all(_ boxes: [Box]) -> Box? { boxes.first.map { boxes.reduce($0) { $0.with($1) } } }
    }

    public struct Part: Sendable {
        // a flat side square to an axis. out: 1 or -1
        struct Side { let axis: Int, out: Double; var at: Double }
        public let name: String
        public private(set) var box: Box
        private(set) var sides: [Side]

        // corners: three for each triangle
        public init(_ name: String, corners: [SIMD3<Float>]) {
            struct Key: Hashable { let axis: Int, isOut: Bool, at: Int }
            var found: [Key: (side: Side, area: Double, box: Box)] = [:]
            let first = corners.first.map(P.init) ?? P()
            var box = Box(low: first, high: first)
            for i in stride(from: 0, to: corners.count - 2, by: 3) {
                let (a, b, c) = (P(corners[i]), P(corners[i + 1]), P(corners[i + 2])), its = Box(low: pointwiseMin(a, pointwiseMin(b, c)), high: pointwiseMax(a, pointwiseMax(b, c)))
                box = box.with(its)
                let way = SurfaceChanges.cross(b - a, c - a), long = SurfaceChanges.length(way)
                guard long > 0, let axis = (0..<3).first(where: { abs(way[$0]) > 0.9999 * long }) else { continue }
                let at = (a[axis] + b[axis] + c[axis]) / 3, key = Key(axis: axis, isOut: way[axis] > 0, at: Int((at * 200).rounded()))
                var side = found[key] ?? (Side(axis: axis, out: way[axis] > 0 ? 1 : -1, at: at), 0, its)
                (side.area, side.box) = (side.area + long / 2, side.box.with(its))
                found[key] = side
            }
            // the larger ones, not the strips a curve is meshed with, which are narrow
            let size = box.size
            sides = found.values.filter { side, area, its in
                let across = PartStops.others[side.axis]
                return across.allSatisfy { its.size[$0] > 0.2 * size[$0] } && area > 0.03 * across.reduce(1) { $0 * size[$1] }
            }.sorted { $0.area > $1.area }.prefix(40).map(\.side)
            (self.name, self.box) = (name, box)
        }

        public func moved(_ by: P) -> Part {
            var part = self
            part.box = box.moved(by)
            for i in sides.indices { part.sides[i].at += by[sides[i].axis] }
            return part
        }

        fileprivate func ends(_ axis: Int) -> (low: Bool, high: Bool) {
            func isFlat(_ at: Double, _ out: Double) -> Bool { sides.contains { $0.axis == axis && $0.out == out && abs($0.at - at) < 0.002 } }
            return (isFlat(box.low[axis], -1), isFlat(box.high[axis], 1))
        }
    }

    public struct Stop: Sendable {
        public enum Kind: Int, Sendable { case middle, against, line }
        public let axis: Int, by, at: Double  // how far it goes to there
        public let kind: Kind
        public let name: String
        public let box: Box  // of the other part
        let isRound: Bool  // from the side of a curve, whose mesh is a little smaller than it is
        public var text: String { "\(["centred on", "against", "in line with"][kind.rawValue]) \(name.replacing(#/[-_]/#, with: " "))" }

        // a frame round both, there. mine: the box of what moves, where it is now
        public func frame(_ mine: Box) -> [P] {
            let both = mine.with(box), across = PartStops.others[axis]
            return [(false, false), (true, false), (true, true), (false, true)].map { a, b in
                var p = P()
                p[axis] = at
                p[across[0]] = (a ? both.high : both.low)[across[0]]
                p[across[1]] = (b ? both.high : both.low)[across[1]]
                return p
            }
        }
    }

    static let others = [[1, 2], [0, 2], [0, 1]]
    private let moving: [Part], rest: [Part]
    public let box: Box  // of what moves, at the start

    // each where it is at the start
    public init?(moving: [Part], rest: [Part]) {
        guard let box = Box.all(moving.map(\.box)) else { return nil }
        (self.moving, self.rest, self.box) = (moving, rest, box)
    }

    // every distance along an axis at which it meets something. by: how far it is now
    private func stops(_ axis: Int, _ by: P) -> [Stop] {
        let (low, high) = (box.low[axis], box.high[axis])
        let mine = moving.flatMap(\.sides).filter { $0.axis == axis }
        func isFlat(_ at: Double, _ out: Double) -> Bool { mine.contains { $0.out == out && abs($0.at - at) < 0.002 } }
        let myLow = isFlat(low, -1), myHigh = isFlat(high, 1)
        return rest.flatMap { part -> [Stop] in
            let its = part.box, (l, h) = (its.low[axis], its.high[axis]), ends = part.ends(axis)
            func stop(_ at: Double, _ from: Double, _ kind: Stop.Kind, _ exact: Bool) -> Stop {
                Stop(axis: axis, by: at - from, at: at, kind: kind, name: part.name, box: its, isRound: !exact)
            }
            var found = [stop((l + h) / 2, (low + high) / 2, .middle, ends.low && ends.high && myLow && myHigh),
                         stop(l, low, .line, ends.low && myLow), stop(h, high, .line, ends.high && myHigh)]
            // they only touch where they are over or beside each other; also a lid's rim on a cup, or a battery on the floor of its case
            guard Self.others[axis].allSatisfy({ its.high[$0] > box.low[$0] + by[$0] && its.low[$0] < box.high[$0] + by[$0] }) else { return found }
            found += [stop(h, low, .against, ends.high && myLow), stop(l, high, .against, ends.low && myHigh)]
            for a in part.sides where a.axis == axis { for b in mine where a.out == -b.out { found.append(stop(a.at, b.at, .against, true)) } }
            return found
        }
    }

    // where it goes for a pointer that far away. now: the numbers in the code; by: how far it was; axes: those it can go along;
    // pixel: one there, in mm; freely: without stops
    public func settle(_ raw: P, now: P, by was: P, axes: [Int], pixel: Double, freely: Bool) -> (by: P, met: [Stop]) {
        func round(_ value: Double, to step: Double) -> Double { (value / step + 0.5).rounded(.down) * step }
        var by = was, met: [Stop] = []
        for axis in axes {
            let near = 7 * pixel, now = now[axis], raw = raw[axis]
            if freely {
                by[axis] = round(now + raw, to: 0.1) - now
                continue
            }
            func off(_ stop: Stop) -> Double { abs(stop.by - raw) }
            let close = stops(axis, by).filter { off($0) < near }, least = close.map(off).min() ?? 0
            // of those a pixel or two apart, such as a plug that is centred in its hole or against one side of it, the middle comes first
            let best = close.filter { off($0) < least + 2 * pixel }.min { a, b in
                a.kind != b.kind ? a.kind.rawValue < b.kind.rawValue : a.isRound != b.isRound ? b.isRound : off(a) < off(b)
            }
            // slid along the other axis, or not away from where it was; by its arrow it can go a hair further
            if abs(raw) < near / 2, axes.count > 1 || best.map({ off($0) >= abs(raw) }) ?? true {
                by[axis] = 0
            } else if let best {
                let exact = now + best.by, even = round(exact, to: 0.1)
                by[axis] = Self.tidy(best.isRound && (best.kind != .middle || abs(even - exact) < 0.02) ? even : exact) - now
                met.append(best)
            } else {
                // round numbers in the code: half millimetres, or more when a pixel is more than that
                by[axis] = round(now + raw, to: [0.5, 1, 5, 10, 50].first { $0 >= pixel * 1.5 } ?? 100) - now
            }
        }
        for axis in 0..<3 { by[axis] = Self.tidy(by[axis]) }
        return (by, met)
    }

    private static func tidy(_ value: Double) -> Double { (value * 1000).rounded() / 1000 + 0 }  // no -0

    // "20 mm right, 5 mm up", as letCAD has the ways
    public static func words(_ by: P) -> String {
        let far = zip(0..<3, [("right", "left"), ("back", "to the front"), ("up", "down")]).filter { by[$0.0] != 0 }.map { axis, ways in
            "\(numberText(abs(by[axis]))) mm \(by[axis] > 0 ? ways.0 : ways.1)"
        }
        return far.isEmpty ? "where it was" : far.joined(separator: ", ")
    }
}
