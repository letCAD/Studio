import Foundation

// What the viewer server says of the tests, on GET /simulation
public struct SimulationPage: Codable, Equatable, Sendable {
    public var file: SimulationFile
    public var error: String?  // simulation.json can't be read
    public var tools: SimulationTools
    public var folder: String  // where the tools are installed
    public var install: String  // the same by hand
    public var installing: String?
    public var installFailure: String?
    public var presets: [PartMaterial]

    public init(file: SimulationFile, error: String?, tools: SimulationTools, folder: String, install: String, installing: String?, installFailure: String?, presets: [PartMaterial]) {
        (self.file, self.error, self.tools, self.folder, self.install) = (file, error, tools, folder, install)
        (self.installing, self.installFailure, self.presets) = (installing, installFailure, presets)
    }

    // the ready one it is, nil for figures of one's own
    public func preset(_ material: PartMaterial?) -> PartMaterial? { presets.first { $0.name == material?.name && $0.stiffness == material?.stiffness } }

    public var missing: [String] { [tools.gmsh == nil ? "Gmsh" : nil, tools.ccx == nil ? "CalculiX" : nil].compactMap { $0 } }

    // what is asked before anything is installed
    public var needs: String {
        let why = [tools.gmsh == nil ? "Gmsh cuts the part into small pieces" : nil, tools.ccx == nil ? "CalculiX works out how they bend" : nil].compactMap { $0 }
        return "Running a test needs \(missing.joined(separator: " and ")), \(missing.count > 1 ? "two free programs" : "a free program") apart from Studio. \(why.joined(separator: ", "))."
    }
    public var asksToInstall: String {
        let from = [tools.gmsh == nil ? "Gmsh from its makers' package on PyPI" : nil, tools.ccx == nil ? "CalculiX from conda-forge" : nil].compactMap { $0 }
        return "Install \(missing.count > 1 ? "them" : "it") now? \(from.joined(separator: ", ")), about \(missing.count > 1 ? 160 : tools.gmsh != nil ? 30 : 125) MB in \(folder)"
    }
}

// the test under way, in /state
public struct SimulationProgress: Codable, Equatable, Sendable {
    public var id: String  // of the test
    public var step: String
    public var answers: Int  // so far, the last of them in result.json; closer ones follow

    public init(id: String, step: String, answers: Int) { (self.id, self.step, self.answers) = (id, step, answers) }
}

// figures as they are said, in mm and MPa
public enum SimulationWords {
    public static func digits(_ n: Double, _ places: Int = 2) -> String {
        let k = pow(10, Double(places))
        return numberText((n * k).rounded() / k + 0)
    }
    // a very small one is said as such, as 0 would say that nothing happened
    public static func mm(_ n: Double) -> String { n != 0 && abs(n) < 0.001 ? "under 0.001 mm" : "\(digits(n, abs(n) < 0.1 ? 3 : 2)) mm" }
    public static func mpa(_ n: Double, of strength: Double? = nil) -> String {
        "\(digits(n, n < 1 ? 2 : n < 10 ? 1 : 0))\(strength.map { " of \(digits($0, 0))" } ?? "") MPa"
    }
    public static func newtons(_ n: Double) -> String { "\(digits(n, n < 10 ? 1 : 0)) N, \(kilos(n))" }
    public static func kilos(_ n: Double) -> String { "\(digits(n / 9.81, n < 98 ? 1 : 0)) kg" }

    static func part(_ name: String) -> String { name.replacingOccurrences(of: "_", with: " ") }
}

private typealias W = SimulationWords

extension SimulationFile {
    // the first "Test 3" that isn't taken
    public var freeName: String {
        var n = tests.count + 1
        while tests.contains(where: { $0.name == "Test \(n)" }) { n += 1 }
        return "Test \(n)"
    }

    // a new test of a part, or the one that was begun and left. Gives its id
    public mutating func add(_ part: String, id: String) -> String {
        guard let blank = tests.firstIndex(where: { $0.presses.isEmpty && $0.held.isEmpty }) else {
            tests.append(SimulationTest(id: id, name: freeName, part: part, held: [], presses: []))
            return id
        }
        if tests[blank].part != part { (tests[blank].part, tests[blank].clear) = (part, nil) }
        return tests[blank].id
    }

    public mutating func duplicate(_ id: String, as new: String) {
        guard let at = tests.firstIndex(where: { $0.id == id }) else { return }
        var copy = tests[at]
        (copy.id, copy.name) = (new, copy.isUnnamed ? freeName : copy.name + " copy")
        tests.insert(copy, at: at + 1)
    }
}

extension SimulationTest {
    public static let directions: [(way: [Double]?, name: String)] = [
        (nil, "Straight in"), ([1, 0, 0], "Towards +X"), ([-1, 0, 0], "Towards −X"), ([0, 1, 0], "Towards +Y"), ([0, -1, 0], "Towards −Y"), ([0, 0, 1], "Up, +Z"), ([0, 0, -1], "Down, −Z"),
    ]

    public var isUnnamed: Bool { name.isEmpty || name.wholeMatch(of: #/Test \d+/#) != nil }
    public var isBalanced: Bool { presses.allSatisfy { $0.opposite != nil } }

    // its own name, or what happens in it
    public var title: String {
        guard isUnnamed else { return name }
        let part = W.part(part), start = part.prefix(1).uppercased() + part.dropFirst()
        let loads = presses.map { "\($0.opposite == nil ? "pushed" : "pinched") at \(W.digits($0.force, $0.force < 10 ? 1 : 0)) N" }
        return loads.isEmpty ? start : "\(start), \(loads.count > 2 ? "pressed in \(loads.count) places" : loads.joined(separator: " and "))"
    }

    // what it needs before it can run
    public func lacks(material: Bool) -> String? {
        !material ? "Choose what it is made of" : presses.isEmpty ? "Nothing presses on it yet" : held.isEmpty && !isBalanced ? "Needs a face that is held" : nil
    }

    // the rarely changed settings that count in it, said while they are folded away
    public func inEffect(_ result: SimulationResult?) -> [String] {
        let loose = (result?.supports ?? []).map(\.part).filter { supports?[$0] == nil }.map(W.part)
        var out = presses.compactMap { p in p.at.radius.flatMap { $0 == 3 ? nil : "\(W.digits(2 * $0)) mm wide" } }
        out += presses.filter { $0.opposite == nil }.compactMap { p in
            p.direction.map { way in "pushed " + (Self.directions.first { $0.way == way }.map { $0.name.prefix(1).lowercased() + $0.name.dropFirst() } ?? "at an angle") }
        }
        if !loose.isEmpty { out.append("held up by the \(loose.joined(separator: " and the "))") }
        out += (supports ?? [:]).sorted { $0.key < $1.key }.map { "\(W.part($0)) \($1 == .out ? "left out" : "glued")" }
        if let limit { out.append("moves at most \(W.digits(limit)) mm") }
        if let clear { out.append("must not reach the \(W.part(clear))") }
        return out
    }

    // what its answer depends on: neither its name, nor the size of a face, which is written after a run
    public var asked: SimulationTest {
        var test = self
        test.name = ""
        for i in test.held.indices { test.held[i].area = nil }
        for i in test.presses.indices { test.presses[i].at.area = nil; test.presses[i].opposite?.area = nil }
        return test
    }

    // the size of each whole face as the run found it, to notice when another one is found later
    public mutating func note(_ result: SimulationResult) {
        func size(_ found: SimulationResult.Found) -> Double { (found.area * 1000).rounded() / 1000 }
        for (i, found) in zip(held.indices, result.held) where held[i].radius == nil && held[i].area == nil { held[i].area = size(found) }
        for (i, found) in zip(presses.indices, result.presses) where presses[i].at.radius == nil && presses[i].at.area == nil { presses[i].at.area = size(found) }
    }

    // a place that isn't found any more, by the name the run gives it: "held 0", "press 1", "opposite 1"
    public subscript(place name: String) -> SimulationPlace? {
        get {
            guard let (kind, n) = Self.split(name) else { return nil }
            return kind == "held" ? held[safe: n] : kind == "press" ? presses[safe: n]?.at : presses[safe: n]?.opposite
        }
        set {
            guard let (kind, n) = Self.split(name), self[place: name] != nil, let newValue else { return }
            if kind == "held" { held[n] = newValue } else if kind == "press" { presses[n].at = newValue } else { presses[n].opposite = newValue }
        }
    }

    private static func split(_ name: String) -> (String, Int)? {
        let words = name.split(separator: " ")
        return words.count == 2 ? Int(words[1]).map { (String(words[0]), $0) } : nil
    }
}

extension SimulationResult {
    public enum Verdict: Sendable { case met, failed, unsure, plain, bad }

    // the outcome in words. strength: of what the part is made of
    public func verdict(_ test: SimulationTest, strength: Double?) -> (kind: Verdict, text: String) {
        if let error { return (.bad, error) }
        var text = "Moves \(W.mm(most?.value ?? 0))"
        if !supports.isEmpty { text += ", held by the \(supports.map { W.part($0.part) }.joined(separator: " and the "))" }
        if let room {
            let part = W.part(room.part)
            text += room.left.map { $0 > 0 ? ", \(W.mm($0)) left to the \(part)" : ", reaches the \(part)" } ?? ", stays clear of the \(part)"
        }
        if let worst, let strength, worst.value > strength { text += ", but would crack first" }
        return (passed.map { $0 ? .met : .failed } ?? (test.limit != nil || test.clear != nil ? .unsure : .plain), text)
    }

    // how sure the answer is. isRunning: closer ones follow
    public func sureness(isRunning: Bool) -> (kind: Verdict, text: String) {
        func percent(_ n: Double) -> String { n < 0.01 ? "less than 1%" : "\(Int((n * 100 - 1e-9).rounded(.up)))%" }
        let change = change.map(percent)
        if isRunning, settled == nil { return (.plain, change.map { "\($0) from the answer before" } ?? "A first, rough answer") }
        if settled == true { return corner == nil ? (.met, "Settled within \(change ?? "1%")") : (.plain, "The movement settled within \(change ?? "1%"), the stress can't") }
        return (.unsure, change.map { "Not settled: \($0) from the answer before" } ?? "Not settled: only a first, rough answer")
    }
}

extension SimulationPlace {
    public typealias P = SIMD3<Double>

    // clicked on a part. box: the part's lowest and highest corner
    public init(at point: P, facing normal: P, in box: (low: P, high: P), radius: Double? = nil) {
        func round(_ v: P) -> [Double] { [v.x, v.y, v.z].map { ($0 * 1e4).rounded() / 1e4 + 0 } }
        self.init(point: round(point), normal: round(normal), box: [round(box.low), round(box.high)], radius: radius)
    }

    // where it is on the part as it is now, as the test works it out
    public func now(in box: (low: P, high: P)?) -> P {
        guard isWhole, let box else { return P(point[safe: 0] ?? 0, point[safe: 1] ?? 0, point[safe: 2] ?? 0) }
        let p = Box3(self.box).moved(V3(point), to: Box3([[box.low.x, box.low.y, box.low.z], [box.high.x, box.high.y, box.high.z]]))
        return P(p.x, p.y, p.z)
    }

    // The other side: straight through the part and out of its far side, along an axis when the surface nearly faces one.
    // corners: three for each triangle of the part
    public func opposite(_ corners: [SIMD3<Float>]) -> SimulationPlace? {
        guard isWhole else { return nil }
        let normal = V3(normal).unit
        var way = -normal
        if let axis = way.array.firstIndex(where: { abs($0) > 0.97 }) {
            var straight = [0.0, 0, 0]
            straight[axis] = way.array[axis] > 0 ? 1 : -1
            way = V3(straight)
        }
        let from = V3(point) - way * 0.01
        func v(_ p: SIMD3<Float>) -> V3 { V3(Double(p.x), Double(p.y), Double(p.z)) }
        var far: (distance: Double, normal: V3)?
        for i in stride(from: 0, to: corners.count - 2, by: 3) {
            let t = Triangle(a: v(corners[i]), b: v(corners[i + 1]), c: v(corners[i + 2])), out = t.across.unit
            if out.dot(way) > 0.3, let d = t.hit(from: from, along: way), d > far?.distance ?? 0 { far = (d, out) }
        }
        guard let far else { return nil }
        let at = from + way * far.distance
        return SimulationPlace(at: P(at.x, at.y, at.z), facing: P(far.normal.x, far.normal.y, far.normal.z), in: (P(box[0][0], box[0][1], box[0][2]), P(box[1][0], box[1][1], box[1][2])), radius: radius)
    }
}
