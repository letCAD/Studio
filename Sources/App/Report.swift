import Foundation

// What the viewer server answers on /state, the same JSON the browser viewer reads.
// Report is mirrored here rather than imported, so the app doesn't link OpenCascade: the runner does the building.
struct EngineState: Decodable {
    let building: String?  // code, draft or exact while busy
    let error: String?
    let base: String?  // where the shown model's files are served, /out/ or /preview/<name>/
    let report: Report?
    let code: Double  // changes when a source file does
}

struct Report: Decodable, Equatable {
    struct Part: Decodable, Equatable, Identifiable {
        let name, file, layer: String
        let volume: Double
        let color: Int?
        var id: String { name }
    }
    struct Value: Decodable, Equatable, Identifiable {
        let key, group, label: String
        let min, max, value, standard: Double
        let toggle: Bool
        var choices: [Double]?
        var advanced: Bool?  // a tuning size, folded away
        var id: String { key }
    }
    // a `code2cad: requirement` of the code and whether the exact build meets it
    struct Requirement: Decodable, Equatable, Identifiable {
        struct Spot: Decodable, Equatable {
            let part: String
            let other: String?
            let value: Double
        }
        let key, group, label: String
        let value: Double
        let check: String?  // wall or gap, nil when it drives the geometry
        let status: String  // drives, met, failed or unchecked
        var measured: Double?
        var spots: [Spot] = []
        var note: String?
        var id: String { key }
    }
    struct Layer: Decodable, Equatable {
        let label: String
        let color: Int
        let visible: Bool
    }
    let id: String
    let draft: Bool
    var title = ""
    var seconds = 0.0
    var focus: [String]?
    var parts: [Part] = []
    var references: [Part] = []
    var notes: [String] = []
    var problems: [String] = []
    var values: [Value] = []
    var layers: [Layer] = []
    var requirements: [Requirement]?
}

// a Swift file of the model, from /code
struct SourceFile: Decodable, Equatable {
    let name, text: String
}
