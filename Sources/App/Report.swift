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
}

// a Swift file of the model, from /code
struct SourceFile: Decodable, Equatable {
    let name, text: String
}
