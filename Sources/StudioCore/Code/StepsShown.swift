import Foundation

// A part shown as it was right after one of its steps, without some of them, or with one elsewhere, while its code stays as it
// is: what the bar and the list say of that. off and move.from are places in the code, step is one in the order shown, all from 0
public struct StepsShown: Equatable, Sendable {
    public struct Move: Equatable, Sendable {
        public let from, to: Int
        public init(from: Int, to: Int) { (self.from, self.to) = (from, to) }
    }

    public struct Problem: Equatable, Sendable {
        public let step: Int  // that broke the shape, in the order shown
        public let text: String
        public let without: Bool  // it is only so without the steps that are off
        public let failed: Bool  // there is no shape at all
        public let whole: Bool  // the code can't even be compiled
    }

    // what the server says of one step: what couldn't be made, or why there is no shape
    public struct Said: Sendable {
        public let problems: [String], error: String?
        public init(problems: [String], error: String?) { (self.problems, self.error) = (problems, error) }
        func has(_ texts: [String]) -> Bool { error.map(texts.contains) ?? problems.contains(where: texts.contains) }
    }

    public var part: CodeSteps.Part
    public var step: Int
    public var off: [Int]
    public var move: Move?

    public init(_ part: CodeSteps.Part, step: Int, off: [Int], move: Move? = nil) { (self.part, self.step, self.off, self.move) = (part, step, off, move) }

    public var atEnd: Bool { step >= part.steps.count - 1 }
    // the eyes in the list changed what the code has
    public var isTurned: Bool { off != part.off }
    public var order: [Int] { move.map { StepMove.order(part.steps.count, $0.from, $0.to) } ?? Array(part.steps.indices) }
    private func title(_ n: Int) -> String { order.indices.contains(n) ? part.steps[order[n]].title : "" }

    // MARK: - the bar

    public var line: String {
        if let move { return "\(title(move.to)) \(move.to < move.from ? "before \(title(move.to + 1))" : "after \(title(move.to - 1))"), not in your code yet" }
        let now = part.off, less = off.filter { !now.contains($0) }, more = now.filter { !off.contains($0) }
        func named(_ some: [Int]) -> String { some.count > 2 ? "\(some.count) steps" : some.map(title).joined(separator: " and ") }
        let turned = [less.isEmpty ? "" : "without \(named(less))", more.isEmpty ? "" : "with \(named(more))"].filter { !$0.isEmpty }.joined(separator: " and ")
        let says = [atEnd ? "" : "after \(title(step)), step \(step + 1) of \(part.steps.count)", turned].filter { !$0.isEmpty }
        return says.isEmpty ? "as it is in the code now" : says.joined(separator: ", ")
    }

    public func words(of problem: Problem) -> String {
        let why = Self.firstSentence(problem.text), broke = "tep \(problem.step + 1), \(title(problem.step)),"
        if let move {
            if problem.whole { return "The part can't be made in this order: \(why)" }
            if problem.step == move.to { return "\(title(move.to)) \(problem.failed ? "can't be made there" : "has a problem there"): \(why)" }
            return "S\(broke) \(problem.failed ? "can't be made any more" : "has a problem then"): \(why)"
        }
        if problem.without {
            let less = off.count { !part.off.contains($0) }
            return "Without \(less > 1 ? "them" : less == 1 ? "it" : "that change"), s\(broke) can't be made: \(why)"
        }
        return "\(problem.step == step ? "This step" : "S\(broke)") broke it: \(why)"
    }

    // the advice after it is in the tooltip
    public static func firstSentence(_ text: String) -> String { text.firstMatch(of: /\.\s+(?=[A-Z])/).map { String(text[..<$0.range.lowerBound]) } ?? text }

    // MARK: - which step it was

    // The first one that says so. ask: for a step, asWritten: with the steps the code has; nil when it doesn't matter any more
    public func broke(_ problems: [String], failed: Bool, ask: (_ step: Int, _ asWritten: Bool) async -> Said?) async -> Problem? {
        guard let first = problems.first else { return nil }
        var without = false
        if isTurned {
            guard let usual = await ask(step, true) else { return nil }
            without = !usual.has(problems)
        }
        for i in 0..<step {
            guard let before = await ask(i, false) else { return nil }
            if before.has(problems) { return Problem(step: i, text: first, without: without, failed: before.error != nil, whole: before.error != nil && i == 0) }
        }
        return Problem(step: step, text: first, without: without, failed: failed, whole: false)
    }

    // MARK: - what a drag and a change of the code mean

    // the place a row dropped at y gets. heights: of the rows in the order shown; row: the one that is dragged
    public static func place(_ y: Double, _ row: Int, heights: [Double], within moves: [Int]) -> Int {
        var top = 0.0, above = 0
        for (i, height) in heights.enumerated() {
            if i != row, top + height / 2 < y { above += 1 }
            top += height
        }
        return min(moves[1], max(moves[0], above))
    }

    // numbers, colours and switches in the code can change without its steps becoming others
    public static func withoutNumbers(_ text: String) -> String { text.replacing(/(?i)#[0-9a-f]{6}\b|\b\d[\d_]*(\.\d+)?|\b(true|false)\b/, with: "0") }

    // two meshes, three corners a triangle, of the same volume and surface in the same place
    public static func isSame(_ a: [SIMD3<Float>], _ b: [SIMD3<Float>]) -> Bool {
        zip(size(a), size(b)).allSatisfy { abs($0 - $1) < 1e-4 * (1 + abs($0)) }
    }

    private static func size(_ corners: [SIMD3<Float>]) -> [Double] {
        var volume = 0.0, area = 0.0, low = SIMD3(repeating: Double.infinity), high = -low
        for i in stride(from: 0, to: corners.count - 2, by: 3) {
            let a = SIMD3<Double>(corners[i]), b = SIMD3<Double>(corners[i + 1]), c = SIMD3<Double>(corners[i + 2]), u = b - a, v = c - a
            let n = SIMD3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x)
            volume += (a * n).sum() / 6
            area += (n * n).sum().squareRoot() / 2
            for p in [a, b, c] { (low, high) = (pointwiseMin(low, p), pointwiseMax(high, p)) }
        }
        return [volume, area, low.x, low.y, low.z, high.x, high.y, high.z]
    }
}

extension CodeSteps.Part {
    // the steps that are commented out in the code, from 0
    public var off: [Int] { steps.indices.filter { steps[$0].off } }
}
