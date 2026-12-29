import Code2CADCore
import Foundation

// a number of the design a little up or down: the sizes, and for a constant or a number in the code those the live program is told
struct Nudged: Sendable {
    let values: [String: Double]
    var numbers: [String: String]? = nil
    var by = 0.0

    // the ones to try, until one builds. A constant is told as when its number is typed. texts: the code now
    static func tries(_ key: String, _ report: Report, values: [String: Double], texts: [String: String], live: LiveSource?) -> [Nudged] {
        if let size = report.values.first(where: { $0.key == key }) {
            let whole = size.whole == true, step = whole ? 1 : min(1, max(0.4, 0.04 * (size.max - size.min)))
            var tries = (whole ? [step, -step] : [step, -step, step / 2, -step / 2]).map { size.value + $0 }.filter((size.min...size.max).contains)
            if let choices = size.choices {  // the next choice up, then down
                tries = Array(choices.filter { $0 > size.value }.prefix(1) + choices.filter { $0 < size.value }.suffix(1))
            }
            return tries.map { Nudged(values: values.merging([key: $0]) { $1 }, by: $0 - size.value) }
        }
        if key.hasPrefix("number:") {
            return PushPullEdit.nudged(key, in: texts).compactMap { file, text, by in
                live?.code.changes(to: LiveCode(texts.merging([file: text]) { $1 }), fresh: true).map { numbers in
                    Nudged(values: values, numbers: Dictionary(uniqueKeysWithValues: numbers.map { ("\($0)", $1) }), by: by)
                }
            }
        }
        guard let live, let constant = scanSizes(texts).lets.first(where: { $0.key == key }), let text = texts[constant.file] else { return [] }
        return constant.nudged().compactMap { number in
            guard let changed = constant.setting(number, in: text), let numbers = live.code.changes(to: LiveCode(texts.merging([constant.file: changed]) { $1 }), fresh: true) else { return nil }
            return Nudged(values: values, numbers: Dictionary(uniqueKeysWithValues: numbers.map { ("\($0)", $1) }), by: (Double(number) ?? constant.value) - constant.value)
        }
    }
}

// the surfaces of a part that a size changes
struct ChangedPart: Sendable {
    let name: String
    let moves: Bool
    let positions: [Float]
    let rates: [Double?]  // mm each triangle goes outwards when the size is one more

    // between two drafts, the second with the size that much more, and maybe of only the parts it touches. nil when one of them isn't there
    static func find(_ before: URL, _ after: URL, by: Double) -> [ChangedPart]? {
        let read = { (folder: URL) in (try? Data(contentsOf: folder.appendingPathComponent("report.json"))).flatMap { try? JSONDecoder().decode(Report.self, from: $0) } }
        guard let a = read(before), let b = read(after) else { return nil }
        let parts = (a.parts + a.references).filter { b.focus?.contains($0.name) ?? true }.map { part in
            let other = (b.parts + b.references).first { $0.name == part.name }
            let mesh = { (folder: URL, file: String?) in file.flatMap { try? Data(contentsOf: folder.appendingPathComponent($0)) }.map(STL.read) ?? [] }
            return SurfaceChanges.Part(name: part.name, before: mesh(before, part.file), after: mesh(after, other?.file))
        }
        return SurfaceChanges.find(parts, anchorsBefore: a.anchors, anchorsAfter: b.anchors).map { change in
            ChangedPart(name: change.name, moves: change.moves, positions: change.positions, rates: change.travel.map { by == 0 ? nil : $0.map { ($0 / by * 1000).rounded() / 1000 } })
        }
    }
}

// What each size and constant of an example changes, found when the examples are made ready to open: finding all of one
// takes from a second to minutes. True for the example as it is, with another number the viewer finds them itself
struct ReadyChanges {
    private struct Part: Codable {
        let name: String
        let moves: Bool
        let mesh: Int  // its file, which other sizes may share
        let at: [Int], rates: [Double]  // the triangles that have a rate
    }
    private struct Found: Codable { let parts: [Part]? }  // nil: no number close to it can be built

    private let folder: URL
    private let all: [String: Found]

    init?(in folder: URL) {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("changes.json")), let all = try? JSONDecoder().decode([String: Found].self, from: data) else { return nil }
        (self.folder, self.all) = (folder, all)
    }

    var keys: Set<String> { Set(all.keys) }

    enum Answer { case parts([ChangedPart]), none, unknown }

    func answer(_ key: String) -> Answer {
        guard let found = all[key] else { return .unknown }
        guard let parts = found.parts else { return .none }
        var out: [ChangedPart] = []
        for part in parts {
            guard let data = try? Data(contentsOf: Self.mesh(part.mesh, folder)), let positions = PackedMesh.read(data) else { return .unknown }
            var rates = [Double?](repeating: nil, count: positions.count / 9)
            for (i, rate) in zip(part.at, part.rates) where rates.indices.contains(i) { rates[i] = rate }
            out.append(ChangedPart(name: part.name, moves: part.moves, positions: positions, rates: rates))
        }
        return .parts(out)
    }

    private static func mesh(_ number: Int, _ folder: URL) -> URL { folder.appendingPathComponent("\(number).mesh") }

    static func write(_ found: [String: [ChangedPart]?], to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var meshes: [Data: Int] = [:], all: [String: Found] = [:]
        for (key, parts) in found.sorted(by: { $0.key < $1.key }) {
            all[key] = Found(parts: try parts?.map { part in
                let data = PackedMesh.write(part.positions), number = meshes[data] ?? meshes.count
                if meshes.updateValue(number, forKey: data) == nil { try data.write(to: mesh(number, folder)) }
                let at = part.rates.indices.filter { part.rates[$0] != nil }
                return Part(name: part.name, moves: part.moves, mesh: number, at: at, rates: at.compactMap { part.rates[$0] })
            })
        }
        try JSONEncoder().encode(all).write(to: folder.appendingPathComponent("changes.json"))
    }

    // Builds the drafts with the program of the examples, several at once
    static func make(_ example: ReadyExamples.Example, _ project: Project, code2cad: URL, to folder: URL) throws {
        guard let data = try? Data(contentsOf: example.shapes.appendingPathComponent("report.json")) else { throw BuildError("the example isn't built") }
        let report = try JSONDecoder().decode(Report.self, from: data), texts = example.original.texts()
        let live = previewBody(example.original) == nil ? nil : try? liveSource(example.original, for: project, code2cad: code2cad)
        let drafts = FileManager.default.temporaryDirectory.appendingPathComponent("changes-\(ProcessInfo.processInfo.processIdentifier)")
        defer { try? FileManager.default.removeItem(at: drafts) }

        @Sendable func draft(_ nudged: Nudged, _ folder: URL) -> Bool {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let params = folder.appendingPathComponent("params.json"), numbers = folder.appendingPathComponent("numbers.json")
            guard (try? JSONEncoder().encode(nudged.values).write(to: params)) != nil, (try? JSONEncoder().encode(nudged.numbers ?? [:]).write(to: numbers)) != nil else { return false }
            let process = Process()
            process.executableURL = example.program
            process.currentDirectoryURL = project.folder
            process.arguments = example.arguments(for: project, code2cad: code2cad, live: nudged.numbers != nil)
                + ["build", folder.path, "--draft", "--params", params.path] + (nudged.numbers == nil ? [] : ["--numbers", numbers.path])
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return false }
            process.waitUntilExit()
            return FileManager.default.fileExists(atPath: folder.appendingPathComponent("report.json").path)
        }

        let plain = drafts.appendingPathComponent("plain")
        guard draft(Nudged(values: [:]), plain) else { throw BuildError("no draft") }
        let keys = report.values.map(\.key) + scanSizes(texts).lets.map(\.key)
        let found = FoundChanges(), places = DispatchSemaphore(value: max(1, ProcessInfo.processInfo.activeProcessorCount / 2)), group = DispatchGroup()
        for (n, key) in keys.enumerated() {
            let tries = Nudged.tries(key, report, values: [:], texts: texts, live: live)
            places.wait()
            Thread.detachNewThread(inside: group) {
                defer { places.signal() }
                for (i, nudged) in tries.enumerated() {
                    let folder = drafts.appendingPathComponent("\(n)-\(i)")
                    defer { try? FileManager.default.removeItem(at: folder) }
                    if draft(nudged, folder), let parts = ChangedPart.find(plain, folder, by: nudged.by) { return found.set(key, parts) }
                }
                found.set(key, nil)
            }
        }
        group.wait()
        try write(found.all, to: folder)
    }
}

private final class FoundChanges: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var all: [String: [ChangedPart]?] = [:]
    func set(_ key: String, _ parts: [ChangedPart]?) { lock.withLock { _ = all.updateValue(parts, forKey: key) } }
}

private extension Thread {
    static func detachNewThread(inside group: DispatchGroup, _ work: @escaping @Sendable () -> Void) {
        group.enter()
        detachNewThread { work(); group.leave() }
    }
}
