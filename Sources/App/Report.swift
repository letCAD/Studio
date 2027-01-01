import StudioCore
import Foundation

// What the viewer server answers on /state, the same JSON the browser viewer reads.
// Report is mirrored here rather than imported, so the app doesn't link OpenCascade: the runner does the building.
struct EngineState: Decodable {
    let building: String?  // code, draft, exact or check while busy
    let error: String?
    let base: String?  // where the shown model's files are served, /out/ or /preview/<name>/
    let report: Report?
    let version: Int?  // of what is shown and being built, nil from an older c2c
    let code: Double  // changes when a source file does
    var current: Bool?  // the model shown was built from the code as it is now
    var colors: [ColorMark]?  // marked in the code, painted over the report's colours
    var testable: Bool?  // the parts' exact files are there, so a test can run
    var simulating: SimulationProgress?
    var installing: String?  // the step of installing Gmsh and CalculiX
    var changes: Bool?  // what each size changes is known already, also while the model is built
}

struct Report: Decodable, Equatable {
    struct Part: Decodable, Equatable, Identifiable {
        var owner: String?  // the struct that makes it
        let name, file, layer: String
        let volume: Double
        let color: Int?
        var material: PartMaterial?  // what the letCAD code says it's made of
        var paint: PartPaint?  // its colour in the letCAD code, and where
        var explode: [Double]?  // where it goes when the model is exploded, in mm at full spread
        var edges: String?  // the file with the lines along its edges, nil from an older c2c
        var id: String { name }
    }
    // a direction to look from, the first is where the camera starts
    struct View: Decodable, Equatable {
        let label: String
        let direction: [Double]
    }
    struct Value: Decodable, Equatable, Identifiable {
        let key, group, label, owner, field: String
        let min, max, value, standard: Double
        let toggle: Bool
        var choices: [Double]?
        var names: [String]?  // what the choices are called, for an enum
        var whole: Bool?  // a count, an Int in the code
        var advanced: Bool?  // a tuning size, folded away
        var id: String { key }
    }
    // a `code2cad: requirement` of the code and whether the exact build meets it
    struct Requirement: Decodable, Equatable, Identifiable {
        struct Spot: Decodable, Equatable {
            let part: String
            let other: String?
            let value: Double
            let points: [[Double]]
        }
        let key, group, label, file: String
        let line: Int  // of its let, from 0
        let value: Double
        let check: String?  // wall or gap, nil when it drives the geometry
        let status: String  // drives, met, failed, unsure or unchecked
        var measured: Double?
        var spots: [Spot] = []
        var note: String?
        var id: String { key }
    }
    // a number the code keeps in a `let`, only shown
    struct Constant: Decodable, Equatable, Identifiable {
        let key, group, label, file: String
        let line: Int  // from 0
        let value: Double
        var id: String { key }
    }
    struct Layer: Decodable, Equatable {
        let label: String
        let color: Int
        let printed, visible: Bool
        let file, find: String?  // where its code is: a file and text in it
    }
    // how near parts come, measured in exact builds of everything
    struct Clearance: Decodable, Equatable {
        let gap, reach: Double
        let fits: [FitList.Fit]
        var quick: Bool?  // measured on the meshes, until Check measures the exact shapes
    }
    let id: String
    let draft: Bool
    var title = ""
    var seconds = 0.0
    var started: Double?  // since 1970
    var steps: [String: Double]?  // seconds each step took
    var timed: BuildTiming.Build? { started.map { .init(started: $0, seconds: seconds, steps: steps ?? [:]) } }
    var focus: [String]?
    var parts: [Part] = []
    var references: [Part] = []
    var notes: [String] = []
    var problems: [String] = []
    var values: [Value] = []
    var layers: [Layer] = []
    var requirements: [Requirement]?
    var constants: [Constant]?
    var clearance: Clearance?
    var views: [View]?
}

// the package's folders, models and code files, from /folders, as the browser's file tree
struct FolderTree: Decodable {
    let current: String  // the model shown
    let top: Folder?
    var changes: [String: String]?  // path: M changed, A added, U not in git yet, D deleted
}

extension FitList.Fit: @retroactive Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        (a.a, a.b, a.kind, a.distance, a.volume) == (b.a, b.b, b.kind, b.distance, b.volume) && a.file == b.file && a.expected == b.expected && a.depth == b.depth && a.points == b.points
    }
}

// a Swift file of the model, from /code
struct SourceFile: Decodable, Equatable {
    struct Git: Decodable, Equatable { var hunks: [GitHunk] = [] }
    let name, text: String
    var git: Git?  // the lines that differ from the last commit, nil outside git
}
