import Foundation

// simulation.json next to code2cad.json: the tests asked of the parts, set in the viewer. The Swift code knows nothing of them.
// Lengths are in mm, forces in N, stresses in MPa
public struct SimulationFile: Codable, Equatable, Sendable {
    public var materials: [String: SimulationMaterial]  // by part, for ones whose code says nothing, such as what isn't written with letCAD
    public var tests: [SimulationTest]

    public init(materials: [String: SimulationMaterial] = [:], tests: [SimulationTest] = []) { (self.materials, self.tests) = (materials, tests) }

    public static func file(in project: URL) -> URL { project.appendingPathComponent("simulation.json") }

    // no file is no tests; one that can't be read is an error, so that it's never written over
    public static func load(_ project: URL) throws -> SimulationFile {
        let file = file(in: project)
        guard FileManager.default.fileExists(atPath: file.path) else { return SimulationFile() }
        do { return try JSONDecoder().decode(SimulationFile.self, from: Data(contentsOf: file)) } catch { throw ConfigError("simulation.json can't be read: \(error)") }
    }

    public func save(_ project: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try (encoder.encode(self) + Data("\n".utf8)).write(to: Self.file(in: project), options: .atomic)
    }
}

public struct SimulationMaterial: Codable, Equatable, Sendable {
    public var name: String
    public var stiffness: Double  // MPa, Young's modulus
    public var strength: Double?  // MPa, where it breaks or stays bent; none when that isn't known
    public var poisson: Double

    public init(_ name: String, stiffness: Double, strength: Double?, poisson: Double) {
        (self.name, self.stiffness, self.strength, self.poisson) = (name, stiffness, strength, poisson)
    }
}

// one question about one part: what holds it, what presses on it, and what counts as passing
public struct SimulationTest: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var part: String
    public var held: [SimulationPlace]  // none when the presses balance each other, as a pinch does
    public var presses: [SimulationPress]
    public var limit: Double?  // mm: passes when no point of the part moves further
    public var clear: String?  // a part that this one must not reach
    public var supports: [String: SimulationSupport]?  // the parts in the way that aren't simply loose, by name

    public init(id: String, name: String, part: String, held: [SimulationPlace], presses: [SimulationPress], limit: Double? = nil, clear: String? = nil) {
        (self.id, self.name, self.part, self.held, self.presses, self.limit, self.clear) = (id, name, part, held, presses, limit, clear)
    }
}

// How a part that the tested one bends into holds it up. Loose is the usual, and not written: the two only push on each other
public enum SimulationSupport: String, Codable, Equatable, Sendable {
    case glued  // to all it touches
    case out  // as if it weren't there
}

// A place clicked on a part, kept as where it is and which way it faces. The faces' own numbers aren't kept: they
// change when a size does. The box is the part's when it was clicked, so a place follows a part that grows
public struct SimulationPlace: Codable, Equatable, Sendable {
    public var point: [Double]
    public var normal: [Double]  // out of the part
    public var box: [[Double]]  // the part's lowest and highest corner
    public var radius: Double?  // a round spot of this size; none for the whole face
    public var area: Double?  // mm² of the whole face, from the first run, to notice when another face is found

    public init(point: [Double], normal: [Double], box: [[Double]], radius: Double? = nil, area: Double? = nil) {
        (self.point, self.normal, self.box, self.radius, self.area) = (point, normal, box, radius, area)
    }

    var isWhole: Bool { point.count == 3 && normal.count == 3 && box.count == 2 && box.allSatisfy { $0.count == 3 } && (point + normal + box[0] + box[1]).allSatisfy(\.isFinite) && V3(normal).length > 0.5 }
}

public struct SimulationPress: Codable, Equatable, Sendable {
    public var at: SimulationPlace
    public var opposite: SimulationPlace?  // the other side: as much force, straight towards the first
    public var force: Double  // N
    public var direction: [Double]?  // none for straight into the surface

    public init(at: SimulationPlace, opposite: SimulationPlace? = nil, force: Double, direction: [Double]? = nil) {
        (self.at, self.opposite, self.force, self.direction) = (at, opposite, force, direction)
    }
}

// what `c2c simulate` is given, in job.json of a folder of its own; it leaves result.json there
public struct SimulationJob: Codable, Sendable {
    public var step, stl: String  // the part's files
    public var others: [Other]  // the rest of the model
    public var test: SimulationTest
    public var material: SimulationMaterial

    public struct Other: Codable, Sendable {
        public var name, step, stl: String
        public var material: SimulationMaterial?

        public init(name: String, step: String, stl: String, material: SimulationMaterial?) { (self.name, self.step, self.stl, self.material) = (name, step, stl, material) }
    }

    public init(step: String, stl: String, others: [Other], test: SimulationTest, material: SimulationMaterial) {
        (self.step, self.stl, self.others, self.test, self.material) = (step, stl, others, test, material)
    }
}

public struct SimulationResult: Codable, Sendable {
    public struct Spot: Codable, Sendable {
        public var value: Double
        public var point: [Double]  // before the load
    }
    public struct Found: Codable, Sendable {  // where a place of the test is on the part now
        public var point: [Double]
        public var area: Double
        public var moved: Double  // mm, the mean over the place, along the force for a press
        public var triangles: [Int]  // of the surface below
    }
    public struct Room: Codable, Sendable {  // what is left to another part
        public var part: String
        public var left: Double?  // mm, below 0 when it's reached; none when nothing moves towards it
        public var point: [Double]?
    }
    public struct Support: Codable, Sendable {  // a part that holds the tested one up
        public var part: String
        public var force: Double  // N, that it is pushed or squeezed with
        public var squash: Double  // mm that its pushed sides come closer
        public var worst: Spot?
        public var strength: Double?  // MPa, that its material takes
        public var points: [Double] = [], triangles: [Int] = [], moves: [Double] = [], stress: [Double] = []

        init(part: String, force: Double, squash: Double) { (self.part, self.force, self.squash) = (part, force, squash) }
    }
    public var error: String?
    public var bare: [String]?  // parts in the way that have no material yet
    public var supports: [Support] = []
    public var unclear: [String]?  // places to pick again: "held 0", "press 1", "opposite 1"
    public var points: [Double] = []  // the surface: x, y, z of each point, before the load
    public var triangles: [Int] = []
    public var moves: [Double] = []  // x, y, z
    public var stress: [Double] = []  // MPa, von Mises
    public var most: Spot?  // the point that moves furthest
    public var squeeze: Double?  // mm the two sides come closer
    public var worst: Spot?  // the highest stress away from what is held or pressed
    public var held: [Found] = []
    public var presses: [Found] = []
    public var opposites: [Found?] = []
    public var room: Room?
    public var elements = 0
    // The mesh gets finer where it matters until the answer stays the same
    public var step = 1  // which answer this is
    public var change: Double?  // how much it differs from the one before, 0.03 for 3%; none for the first
    public var settled: Bool?  // none while a closer one is on its way
    public var corner: [Double]?  // the sharp inside corner where the stress has no end
    public var seconds = 0.0
    public var passed: Bool?  // none without a rule, or when the part would break before it can pass
    public var notes: [String] = []

    public init() {}
}
