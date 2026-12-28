import Foundation

// How near two parts come, as the build measured it, sorted out for the panel and the marks on the model:
// overlaps in red, parts nearer than the gap asked for in orange, pairs meant to touch or press in grey.
public enum FitList {
    public struct Fit: Codable, Sendable {
        public let a, b: String
        public let kind: String  // overlap, touch or gap
        public let distance, volume: Double
        public let points: [[Double]]?
        public let file: String?
        public let expected: Bool
        public let depth: Double?  // mm one goes into the other, in place of the volume from the quick check
        public init(a: String, b: String, kind: String, distance: Double, volume: Double, points: [[Double]]? = nil, file: String? = nil, expected: Bool = false, depth: Double? = nil) {
            (self.a, self.b, self.kind, self.distance, self.volume, self.points, self.file, self.expected, self.depth) = (a, b, kind, distance, volume, points, file, expected, depth)
        }
    }

    public struct Item: Codable, Sendable, Equatable {
        public let index: Int  // in the build's list
        public let key: String  // "battery / housing", also what the panel shows
        public let kind: String  // overlap, close or expected
        public let amount: String  // "0.12 mm³", "0.30 mm deep", "touching" or "0.15 mm"
        public let title: String  // the tooltip
    }

    public struct Summary: Codable, Sendable, Equatable {
        public let gap: Double  // the gap used, no more than how far pairs were measured
        public let text: String  // "no clashes", "1 overlap, 2 too close"
        public let items: [Item]
    }

    // overlap, close or expected, or nil when the pair isn't nearer than the gap
    public static func kind(_ fit: Fit, gap: Double) -> String? {
        if fit.kind == "overlap" { return fit.expected ? "expected" : "overlap" }
        if fit.distance >= gap { return nil }
        return fit.expected ? "expected" : "close"
    }

    public static func pairName(_ fit: Fit) -> String {
        [fit.a, fit.b].filter { !$0.isEmpty }.map { $0.replacingOccurrences(of: "_", with: " ") }.joined(separator: " / ")
    }

    // gap: the one the person set, or the build's when nil
    public static func summary(_ fits: [Fit], gap asked: Double?, buildGap: Double, reach: Double) -> Summary {
        let gap = min(asked ?? buildGap, reach)
        let items = fits.enumerated().compactMap { index, fit -> Item? in
            guard let kind = kind(fit, gap: gap) else { return nil }
            let amount = fit.kind == "overlap" ? fit.depth.map { "\(fixed($0, 2)) mm deep" } ?? "\(fixed(fit.volume, 2)) mm³" : fit.kind == "touch" ? "touching" : "\(fixed(fit.distance, 2)) mm"
            let title = kind == "expected"
                ? (fit.kind == "overlap" ? "Meant to overlap, listed in code2cad.json under clearance.pressed" : "Meant to touch, listed in code2cad.json under clearance.touching")
                : fit.kind == "touch" && fit.depth != nil ? "Touching, or in each other by \(fixed(fit.depth!, 2)) mm: press Check to know. Click to look at it" : "Click to look at it"
            return Item(index: index, key: pairName(fit), kind: kind, amount: amount, title: title)
        }
        let overlaps = items.filter { $0.kind == "overlap" }.count, close = items.filter { $0.kind == "close" }.count
        let parts = [overlaps > 0 ? "\(overlaps) overlap\(overlaps > 1 ? "s" : "")" : nil, close > 0 ? "\(close) too close" : nil].compactMap { $0 }
        return Summary(gap: gap, text: parts.isEmpty ? "no clashes" : parts.joined(separator: ", "), items: items)
    }
}

// as JavaScript's toFixed
func fixed(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", value) }
