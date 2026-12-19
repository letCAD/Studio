import Foundation
import OCCTSwift
import Code2CADCore

// written last, so its presence means the folder is complete
public struct Report: Codable {
    public struct Part: Codable {
        public let name, file, layer: String
        public let volume: Double
        public let color: Int?
        public let explode: [Double]
    }
    public struct Value: Codable {
        public let key, group, label, owner, field: String
        public let min, max, value, standard: Double
        public let toggle: Bool
    }
    public let id: String
    public let draft: Bool
    public var title = ""
    public var seconds = 0.0
    public var parts: [Part] = []
    public var references: [Part] = []
    public var info: [String] = []
    public var notes: [String] = []
    public var problems: [String] = []
    public var values: [Value] = []
    public var layers: [Layer] = []
    public var views: [View] = []
    public var anchors: [String: [Double]]?

    func write(to folder: URL) throws {
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent("report.json"), options: .atomic)
    }
}

public func build<D: Design>(_ model: D, standard: D = D(), config: Config, into out: URL, draft: Bool) throws -> Report {
    let started = Date()
    var report = Report(id: UUID().uuidString, draft: draft)
    report.title = config.title ?? "code2CAD"
    report.views = config.views?.map { View(label: $0.label, direction: $0.from) }
        ?? [View(label: "Angle", direction: [1, -1.3, 0.8]), View(label: "Front", direction: [0, -1, 0.001]),
            View(label: "Side", direction: [1, 0, 0.001]), View(label: "Top", direction: [0, -0.001, 1])]
    report.values = D.parameters.map {
        let place = D.place(of: $0.path)
        return .init(key: $0.key, group: $0.group, label: $0.label, owner: place.owner, field: place.field, min: $0.range.lowerBound,
                     max: $0.range.upperBound, value: model[keyPath: $0.path], standard: standard[keyPath: $0.path], toggle: $0.toggle)
    }

    let a = try model.assemble(draft: draft)
    report.anchors = a.anchors
    var layers = (config.layers ?? []).map {
        Layer(label: $0.label, color: color($0.color) ?? 0x999999, printed: $0.printed ?? true, visible: $0.visible ?? true, file: $0.code?.first, find: $0.code?.dropFirst().first)
    }
    // parts that no layer in code2cad.json lists
    func layer(_ name: String, printed: Bool) -> String {
        if let rule = config.layers?.first(where: { $0.parts.contains { matches($0, name) } }) { return rule.label }
        let label = printed ? "Parts" : "Not printed"
        if !layers.contains(where: { $0.label == label }) {
            layers.append(Layer(label: label, color: printed ? 0x5b8ec4 : 0xd9c65a, printed: printed, visible: true, file: nil, find: nil))
        }
        return label
    }

    let files = FileManager.default
    try? files.removeItem(at: out.appendingPathComponent("report.json"))
    try files.createDirectory(at: out.appendingPathComponent("reference"), withIntermediateDirectories: true)
    func entry(_ name: String, _ shape: Shape, _ file: String, printed: Bool, volume: Double? = nil) -> Report.Part {
        let rules = (config.parts ?? []).filter { matches($0.match, name) }
        return .init(name: name, file: file, layer: layer(name, printed: printed), volume: volume ?? (shape.volume ?? 0) / 1000,
                     color: rules.first(where: { $0.color != nil })?.color.flatMap(color), explode: rules.first(where: { $0.explode != nil })?.explode ?? [0, 0, 0])
    }
    for (name, shape) in a.parts {
        try Exporter.writeSTL(shape: shape, to: out.appendingPathComponent("\(name).stl"), deflection: draft ? 0.05 : 0.02)
        report.parts.append(entry(name, shape, "\(name).stl", printed: true))
        if !shape.isValid || shape.solidCount != 1 { report.problems.append("\(name) is not one valid solid") }
        if draft { continue }
        try Exporter.writeSTEP(shape: shape, to: out.appendingPathComponent("\(name).step"), name: name)
        if let open = openEdges(shape) {
            if open > 0 { report.problems.append("\(name) mesh has \(open) open edges") }
        } else {
            report.problems.append("\(name) could not be meshed")
        }
    }
    for (name, shape) in a.references {
        let file = "reference/\(name).stl"
        let cache = ReferenceCache(name, shape)
        try cache.file("stl", into: out.appendingPathComponent(file)) { try Exporter.writeSTL(shape: shape, to: $0, deflection: 0.05) }
        report.references.append(entry(name, shape, file, printed: false, volume: try cache.volume { (shape.volume ?? 0) / 1000 }))
        if !draft { try cache.file("step", into: out.appendingPathComponent("reference/\(name).step")) { try Exporter.writeSTEP(shape: shape, to: $0, name: name) } }
    }
    for (name, first, second) in a.clashes where !draft {
        guard let volume = overlap(first, second) else { report.problems.append("could not check \(name)"); continue }
        if volume > 0.01 { report.problems.append("overlap \(name): \(mm(volume)) mm3") }
    }

    report.layers = layers
    report.notes = a.notes
    report.info = a.info
    report.seconds = Date().timeIntervalSince(started)
    try report.write(to: out)
    return report
}

// a big reference that doesn't change, such as an imported board, keeps its mesh, STEP and volume between builds;
// it's known by its name, bounds and how many solids, faces and edges it has, so a change to its shape makes new ones
struct ReferenceCache {
    static let least = 1000  // faces: smaller references are quicker to make again than to trust a key
    let base: URL?

    init(_ name: String, _ shape: Shape) {
        let faces = shape.subShapeCount(ofType: .face)
        guard faces >= Self.least, let b = shape.bounds else { base = nil; return }
        let numbers = [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z].map { String(format: "%.4f", $0) }
        let counts = [shape.solidCount, faces, shape.subShapeCount(ofType: .edge)].map(String.init)
        let key = (numbers + counts).joined(separator: "_")
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/code2cad-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        base = folder.appendingPathComponent("\(name)-\(key)")
    }

    // the cached file, linked into place, or a new one written and kept
    func file(_ kind: String, into target: URL, make: (URL) throws -> Void) throws {
        let files = FileManager.default
        guard let base else { return try make(target) }
        let kept = base.appendingPathExtension(kind)
        if !files.fileExists(atPath: kept.path) {
            let fresh = base.appendingPathExtension("\(kind).\(ProcessInfo.processInfo.processIdentifier)")
            try make(fresh)
            try? files.moveItem(at: fresh, to: kept)
            try? files.removeItem(at: fresh)
        }
        try? files.removeItem(at: target)
        do { try files.linkItem(at: kept, to: target) } catch { try files.copyItem(at: kept, to: target) }
    }

    func volume(_ measure: () -> Double) throws -> Double {
        guard let base else { return measure() }
        let kept = base.appendingPathExtension("volume")
        if let text = try? String(contentsOf: kept, encoding: .utf8), let value = Double(text) { return value }
        let value = measure()
        try String(value).write(to: kept, atomically: true, encoding: .utf8)
        return value
    }
}
