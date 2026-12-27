import Foundation
import OCCTSwift
import Code2CADCore
import Parallel

// written last, so its presence means the folder is complete
public struct Report: Codable {
    public struct Part: Codable {
        public let name, file, layer: String
        public let volume: Double
        public let color: Int?  // the letCAD code's, then code2cad.json's
        public let explode: [Double]
        public var edges: String? = nil  // the file with the lines the viewers draw along its edges, see EdgeLines
        public var paint: PartPaint? = nil  // its colour in the letCAD code, and where
        public var material: PartMaterial? = nil  // what the letCAD code says it's made of, and where
        public var owner: String? = nil  // the struct that makes it
    }
    public struct Value: Codable {
        public let key, group, label, owner, field: String
        public let min, max, value: Double
        public var standard: Double  // the code's own
        public let toggle: Bool
        public var choices: [Double]? = nil  // the only values allowed
        public var whole: Bool? = nil  // true for a count, an Int in the code
        public var advanced: Bool? = nil  // true for a tuning size, folded away in the viewer
    }
    // how near two parts come, for the viewer to colour and list
    public struct Fit: Codable {
        public let a, b: String
        public let kind: String  // overlap, touch or gap
        public let distance, volume: Double  // mm and mm³
        public let points: [[Double]]?  // the nearest point on each, or the middle of the overlap
        public let file: String?  // the overlap as STL
        public let expected: Bool  // meant to touch, or to overlap when pressed, in code2cad.json
        public var depth: Double? = nil  // mm one goes into the other, from the quick check, which doesn't know the volume
    }
    public struct Clearance: Codable {
        public let gap, reach: Double  // mm: the gap asked for, and how far pairs were measured
        public let fits: [Fit]
        public var quick: Bool? = nil  // true when measured on the meshes, see checkFitQuickly
    }
    public let id: String
    public let draft: Bool
    public var title = ""
    public var seconds = 0.0  // from the builder's launch
    public var started: Double? = nil  // when the builder was launched, seconds since 1970
    public var focus: [String]? = nil  // the parts a focused build was asked for
    public var parts: [Part] = []
    public var references: [Part] = []
    public var info: [String] = []
    public var notes: [String] = []
    public var problems: [String] = []
    public var values: [Value] = []
    public var layers: [Layer] = []
    public var steps: [String: Double]? = nil  // seconds each step took, to time the next build's progress
    public var views: [View] = []
    public var anchors: [String: [Double]]?
    public var clearance: Clearance? = nil  // nil in drafts and focused builds, which aren't checked
    public var requirements: [Requirement]? = nil  // the code's `code2cad: requirement`s, checked in exact builds of everything
    public var constants: [ConstantMark]? = nil  // the numbers the code keeps in a `let`, only shown

    func write(to folder: URL) throws {
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent("report.json"), options: .atomic)
    }

    // the colour the viewers paint each part, 0xRRGGBB by name, for the files that carry it
    func partColors(_ marks: [ColorMark]) -> [String: Int] {
        let all = parts + references
        let paints = Dictionary(all.compactMap { part in part.paint.map { (part.name, $0) } }, uniquingKeysWith: { a, _ in a })
        let assignment = ColorAssignment(marks: marks, parts: all.map { (name: $0.name, json: $0.color, layer: $0.layer) },
                                         layers: layers.map { (label: $0.label, file: $0.file, find: $0.find) }, sizes: [], paints: paints)
        return Dictionary(all.map { part in
            (part.name, assignment.color(ofPart: part.name, json: part.color, layer: part.layer, marks: marks, layers: layers.map { (label: $0.label, color: $0.color) }))
        }, uniquingKeysWith: { a, _ in a })
    }
}

// every part of an exact build of the whole model in one STEP, next to the stl/ and step/ folders
let assemblyFile = "assembly.step"
// every printed part side by side in one 3MF, for a slicer
let plateFile = "plate.3mf"

// a printed part with its colour, from the STL in the build's folder, so the 3MF has the same triangles
func plateItem(_ part: Report.Part, in folder: URL, color: Int) throws -> ThreeMF.Item {
    ThreeMF.Item(name: part.name, positions: STL.read(try Data(contentsOf: folder.appendingPathComponent(part.file))), color: color)
}

// a draft's instant preview: beside it, one of other sizes shows which parts they touch
let previewFile = "preview.json"

// a line the server reads from the log while building: the step, how much of it is done, and of how much
func progress(_ step: String, _ done: Int, _ total: Int, since: Date) {
    print("PROGRESS\t\(step)\t\(done)\t\(total)\t\(since.timeIntervalSince1970)")
    fflush(nil)
}

// What OpenCascade made of a model, the slowest step of most builds
struct Made {
    let assembly: Assembly
    let problems: [String]
    let paints: [String: PartPaint], materials: [String: PartMaterial]
    let preview: String?

    init<D: Design>(_ model: D, draft: Bool, only: Set<String>?, preview: String? = nil) throws {
        var a = try model.assemble(draft: draft, only: only)
        if let only {  // the rest isn't wanted, and isn't checked
            a.parts = a.parts.filter { only.contains($0.0) }
            a.references = a.references.filter { only.contains($0.0) }
            a.clashes = []
        }
        // the build goes on without a part whose sketch can't be made, so its checks alone would all pass
        self.preview = preview ?? model.preview(only: only)
        var problems: [String]
        (problems, a.notes) = UnsolvedSketches(preview: self.preview).sort(a.notes)
        if only == nil, a.parts.isEmpty, a.references.isEmpty { problems.append("no part was made") }
        (assembly, self.problems, paints, materials) = (a, problems, model.paints(only: only), model.materials(only: only))
    }
}

// Keeps a draft's shapes for the exact build after it, unless the draft leaves something out. letCAD's leave out only the
// threads, and the instant preview says when there are any. Without one the draft is built as the exact model is, so a
// thread the preview missed makes a draft slow, never an exact model without it
public final class KeptShapes {
    private var made: Made?

    public init() {}

    func make<D: Design>(_ model: D, draft: Bool, only: Set<String>?) throws -> Made {
        if let made { return made }
        guard draft, !D.hasOwnDraft, let preview = model.preview(only: only), !preview.contains("The thread is not in the instant preview") else {
            return try Made(model, draft: draft, only: only)
        }
        let made = try Made(model, draft: false, only: only, preview: preview)
        self.made = made
        return made
    }

    // A shape keeps its mesh, and the next one is made from it, so a draft's goes on a copy: the exact files are then the
    // same as those of a build of their own
    func toMesh(_ shape: Shape, draft: Bool) -> Shape {
        guard draft, made != nil else { return shape }
        if let copy = shape.copy(copyGeometry: false) { return copy }
        made = nil
        return shape
    }
}

// A draft that is there already, to make another one from with other sizes: only what differs is built
struct EarlierDraft {
    let folder: URL, report: Report, preview: String

    init?(_ folder: URL) {
        guard let preview = try? String(contentsOf: folder.appendingPathComponent(previewFile), encoding: .utf8),
              let report = try? JSONDecoder().decode(Report.self, from: Data(contentsOf: folder.appendingPathComponent("report.json"))), report.draft else { return nil }
        (self.folder, self.report, self.preview) = (folder, report, preview)
    }

    // The parts touched: the same solid somewhere else is its mesh moved. nil when they don't go by the names in the preview
    func changed(_ touched: TouchedParts, into out: URL, build: (Set<String>) throws -> Report) throws -> Report? {
        let files = FileManager.default
        let known = Dictionary((report.parts + report.references).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        guard touched.moved.keys.allSatisfy({ known[$0] != nil }) else { return nil }
        var made = Report(id: UUID().uuidString, draft: true)
        if !touched.others.isEmpty {
            made = try build(touched.others)
            guard Set((made.parts + made.references).map(\.name)) == touched.others else { return nil }
            try files.removeItem(at: out.appendingPathComponent("report.json"))
        }
        let printed = Set(report.parts.map(\.name))
        for (name, move) in touched.moved {
            let part = known[name]!, to = out.appendingPathComponent(part.file)
            try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try STL.write(move(STL.read(Data(contentsOf: folder.appendingPathComponent(part.file))))).write(to: to)
            if printed.contains(name) { made.parts.append(part) } else { made.references.append(part) }
        }
        made.focus = touched.names.sorted()
        made.anchors = report.anchors
        try made.write(to: out)
        return made
    }
}

// quick: for the viewers, clashes and requirements are checked on the meshes. The whole check is for `letcad build`, exports and the viewers' Check button
public func build<D: Design>(_ model: D, standard: D = D(), config: Config, requirements: [RequirementMark] = [], constants: [ConstantMark] = [], colors: [ColorMark] = [], structs: [String: String] = [:], into out: URL, draft: Bool, quick: Bool = false, only: Set<String>? = nil, shapes: KeptShapes? = nil, launched: Date = Date()) throws -> Report {
    useAllCores()
    let started = launched
    var steps: [String: Double] = [:]
    var stepStart = Date()
    func finish(_ step: String) { steps[step] = Date().timeIntervalSince(stepStart); stepStart = Date() }
    var report = Report(id: UUID().uuidString, draft: draft)
    report.views = config.views?.map { View(label: $0.label, direction: $0.from) }
        ?? [View(label: "Angle", direction: [1, -1.3, 0.8]), View(label: "Front", direction: [0, -1, 0.001]),
            View(label: "Side", direction: [1, 0, 0.001]), View(label: "Top", direction: [0, -0.001, 1])]
    report.values = D.parameters.map {
        let place = D.place(of: $0.written)
        return .init(key: $0.key, group: $0.group, label: $0.label, owner: place.owner, field: place.field, min: $0.range.lowerBound,
                     max: $0.range.upperBound, value: model[keyPath: $0.path], standard: standard[keyPath: $0.path], toggle: $0.toggle, choices: $0.choices,
                     whole: $0.isWhole ? true : nil, advanced: $0.isAdvanced ? true : nil)
    }

    progress("shapes", 0, 1, since: stepStart)
    let made = try shapes?.make(model, draft: draft, only: only) ?? Made(model, draft: draft, only: only)
    let a = made.assembly, paints = made.paints, materials = made.materials
    report.problems = made.problems
    report.focus = only?.sorted()
    finish("shapes")
    report.title = config.title ?? a.title ?? "code2CAD"
    report.anchors = a.anchors
    var layers = (config.layers ?? []).map {
        Layer(label: $0.label, color: color($0.color) ?? 0x999999, printed: $0.printed ?? true, visible: $0.visible ?? true, file: $0.code?.first, find: $0.code?.dropFirst().first)
    }
    // parts that no layer in code2cad.json lists
    func layer(_ name: String, printed: Bool) -> String {
        if let rule = config.layers?.first(where: { $0.parts.contains { matches($0, name) } }) { return rule.label }
        if let owner = a.owners?[name] {  // a layer for each part, whose code is its struct
            let label = partLabel(name)
            if !layers.contains(where: { $0.label == label }) {
                layers.append(Layer(label: label, color: paints[name]?.rgb ?? (printed ? 0x5b8ec4 : 0xd9c65a), printed: printed, visible: true,
                                    file: structs[owner], find: structs[owner].map { _ in "struct \(owner)" }))
            }
            return label
        }
        let label = printed ? "Parts" : "Reference"
        if !layers.contains(where: { $0.label == label }) {
            layers.append(Layer(label: label, color: printed ? 0x5b8ec4 : 0xd9c65a, printed: printed, visible: true, file: nil, find: nil))
        }
        return label
    }

    let files = FileManager.default
    try? files.removeItem(at: out.appendingPathComponent("report.json"))
    try? files.removeItem(at: out.appendingPathComponent(assemblyFile))
    try? files.removeItem(at: out.appendingPathComponent(plateFile))
    // STL and 3MF for the slicer and STEP for CAD, each in its own folder: stl/, 3mf/, step/, with the references in a reference/
    // folder in stl/ and step/. They aren't printed, so they have no 3MF
    try files.createDirectory(at: out.appendingPathComponent("stl/reference"), withIntermediateDirectories: true)
    if !draft { try files.createDirectory(at: out.appendingPathComponent("step/reference"), withIntermediateDirectories: true) }
    try files.createDirectory(at: out.appendingPathComponent("edges/reference"), withIntermediateDirectories: true)  // for the viewers
    if draft { try? made.preview?.write(to: out.appendingPathComponent(previewFile), atomically: true, encoding: .utf8) }
    func entry(_ name: String, _ shape: Shape, _ file: String, edges: String, printed: Bool, volume: Double? = nil) -> Report.Part {
        let rules = (config.parts ?? []).filter { matches($0.match, name) }
        return .init(name: name, file: file, layer: layer(name, printed: printed), volume: volume ?? (shape.volume ?? 0) / 1000,
                     color: paints[name]?.rgb ?? rules.first(where: { $0.color != nil })?.color.flatMap(color),
                     explode: rules.first(where: { $0.explode != nil })?.explode ?? [0, 0, 0], edges: edges, paint: paints[name], material: materials[name], owner: a.owners?[name])
    }
    for (n, (name, shape)) in a.parts.enumerated() {
        progress("mesh", n, a.parts.count, since: stepStart)
        let deflection = draft ? 0.05 : 0.02, edges = "edges/\(name).json", meshed = shapes?.toMesh(shape, draft: draft) ?? shape
        try Exporter.writeSTL(shape: meshed, to: out.appendingPathComponent("stl/\(name).stl"), deflection: deflection)
        try EdgeLines(meshed, deflection: deflection).write(to: out.appendingPathComponent(edges))
        report.parts.append(entry(name, shape, "stl/\(name).stl", edges: edges, printed: true))
        if !shape.isValid || shape.solidCount != 1 { report.problems.append("\(name) is not one valid solid") }
        if draft { continue }
        try writePartSTEP(shape, name: name, to: out.appendingPathComponent("step/\(name).step"))
        if let open = openEdges(shape) {
            if open > 0 { report.problems.append("\(name) mesh has \(open) open edges") }
        } else {
            report.problems.append("\(name) could not be meshed")
        }
    }
    finish("mesh")
    for (n, (name, shape)) in a.references.enumerated() {
        progress("references", n, a.references.count, since: stepStart)
        let file = "stl/reference/\(name).stl", edges = "edges/reference/\(name).json"
        let cache = ReferenceCache(name, shape), meshed = shapes?.toMesh(shape, draft: draft) ?? shape
        try cache.file("stl", into: out.appendingPathComponent(file)) { try Exporter.writeSTL(shape: meshed, to: $0, deflection: 0.05) }
        try cache.file("edges", into: out.appendingPathComponent(edges)) { try EdgeLines(meshed, deflection: 0.05).write(to: $0) }
        report.references.append(entry(name, shape, file, edges: edges, printed: false, volume: try cache.volume { (shape.volume ?? 0) / 1000 }))
        if !draft { try cache.file("step", into: out.appendingPathComponent("step/reference/\(name).step")) { try writePartSTEP(shape, name: name, to: $0) } }
    }
    finish("references")
    report.layers = layers
    let partColors = report.partColors(colors)
    if !draft {
        progress("3mf", 0, report.parts.count, since: stepStart)
        try files.createDirectory(at: out.appendingPathComponent("3mf"), withIntermediateDirectories: true)
        var plate: [ThreeMF.Item] = []
        for (n, part) in report.parts.enumerated() {
            let item = try plateItem(part, in: out, color: partColors[part.name]!)
            try ThreeMF.write(title: part.name, [item]).write(to: out.appendingPathComponent("3mf/\(part.name).3mf"))
            plate.append(item)
            progress("3mf", n + 1, report.parts.count, since: stepStart)
        }
        // a focused build has only some parts, so it writes no plate
        if only == nil && !plate.isEmpty { try ThreeMF.write(title: report.title, plate).write(to: out.appendingPathComponent(plateFile)) }
        finish("3mf")
    }
    // the whole model in one STEP, for CAD; a focused build has only some parts, so it writes none
    if !draft && only == nil {
        progress("assembly", 0, 1, since: stepStart)
        func items(_ shapes: [(String, Shape)]) -> [AssemblyItem] {
            shapes.map { AssemblyItem(name: $0.0, shape: $0.1, color: partColors[$0.0]!) }
        }
        do {
            try writeAssemblySTEP(title: report.title, parts: items(a.parts), references: items(a.references),
                                  to: out.appendingPathComponent(assemblyFile))
        } catch {
            report.problems.append("the assembly STEP was not written: \(error)")
        }
        finish("assembly")
    }
    var meshes: [BuiltMesh]?
    if !draft && only == nil {
        if quick {
            meshes = report.parts.map { BuiltMesh($0.name, out.appendingPathComponent($0.file), deflection: 0.02) }
                + report.references.map { BuiltMesh($0.name, out.appendingPathComponent($0.file), deflection: 0.05) }
        }
        let (clearance, problems) = try meshes.map { checkFitQuickly(a, config.clearance, meshes: $0, since: stepStart) } ?? checkFit(a, config.clearance, into: out, since: stepStart)
        report.clearance = clearance
        report.problems += problems
        finish("checks")
    }
    if !constants.isEmpty { report.constants = constants }
    report.layers = layers
    report.notes = a.notes
    report.info = a.info
    report.started = started.timeIntervalSince1970
    if !requirements.isEmpty {
        if !draft && only == nil {
            let (checked, problems) = checkRequirements(requirements, a, meshes: meshes, since: stepStart)
            report.requirements = checked
            report.problems += problems
            finish("requirements")
        } else {
            report.requirements = uncheckedRequirements(requirements)
        }
    }
    report.steps = steps
    report.seconds = Date().timeIntervalSince(started)
    try report.write(to: out)
    return report
}

// a big reference that doesn't change, such as an imported board, keeps its mesh, STEP and volume between builds;
// it's known by its name, bounds and how many solids, faces and edges it has, so a change to its shape makes new ones
struct ReferenceCache {
    static let least = 1000  // faces: smaller references are quicker to make again than to trust a key
    static let version = 2  // of how the files are written: 2 since the STEPs have the part's own name
    let base: URL?

    init(_ name: String, _ shape: Shape) {
        let faces = shape.subShapeCount(ofType: .face)
        guard faces >= Self.least, let b = shape.bounds else { base = nil; return }
        let numbers = [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z].map { String(format: "%.4f", $0) }
        let counts = [shape.solidCount, faces, shape.subShapeCount(ofType: .edge)].map(String.init)
        let key = (numbers + counts).joined(separator: "_")
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/code2cad-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        base = folder.appendingPathComponent("\(name)-\(key)-\(Self.version)")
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
