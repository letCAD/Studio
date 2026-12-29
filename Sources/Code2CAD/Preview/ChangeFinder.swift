import Code2CADCore
import Foundation

// Finds which surfaces a size moves, to show on the page: a draft with the size changed a little is compared with one of
// the model as it is. Several are built at once, also of the sizes the page asks about next. All of it is used on the server's queue
final class ChangeFinder: @unchecked Sendable {
    typealias Done = @Sendable (Result<[ChangedPart], Refusal>) -> Void

    // a size being tried
    private struct Search {
        let turn: Int
        var waiting: [Done]  // none for one that is found ahead
        let folder: URL
        var tries: [Nudged]  // left to try
        var by = 0.0  // how much more the size is in the one tried now
        var process: Process?
        var ready = false
    }

    private let queue: DispatchQueue, builder: Builder
    private let ready: ReadyExamples.Example?, changes: ReadyChanges?  // the example's, see readyChanges
    private var finding: [String: Search] = [:]  // by size, those being built now
    private var ahead: [String] = []  // the sizes the page asks about next
    private var found: [String: [ChangedPart]?] = [:]  // what each changes in the model as it is, nil when no number close to it can be built
    private var kept: KeptChanges?  // where that is kept for the next time the model is the same, nil until looked for
    private var keepsFound = false  // something was found since
    private var plain: (folder: URL, process: Process?)?  // a draft of the model as it is, kept until that changes
    private var original: (code: [String: Date], same: Bool)?  // whether that code is the example's
    private var turns = 0

    init(_ queue: DispatchQueue, _ builder: Builder, ready: ReadyExamples.Example?) {
        (self.queue, self.builder, self.ready) = (queue, builder, ready)
        changes = ready.flatMap { ReadyChanges(in: $0.changes) }
    }

    var running: [Process] { ([plain?.process] + finding.values.map(\.process)).compactMap { $0 } }

    // what each size changes is known already, so it can be asked while the model is built
    var knowsAll: Bool { readyChanges() != nil }

    private static let notNow = Refusal(.notNow, "not now")
    private static let cannot = Refusal(.impossible, "no number close to it can be built")

    // next: the sizes that are asked about after this one, found meanwhile
    func find(_ key: String, next: [String], _ done: @escaping Done) {
        switch readyChanges()?.answer(key) {
        case .parts(let parts): return done(.success(parts))
        case .some(.none): return done(.failure(Self.cannot))
        case .unknown, nil: break
        }
        guard builder.stage != .draft, builder.stage != .code, let shown = builder.shown, let report = Report.read(in: shown.folder) else {
            return done(.failure(Self.notNow))
        }
        recall()
        if !next.isEmpty { ahead = next }
        if let known = found[key] {
            Self.answer(known, [done])
        } else if finding[key] != nil {
            finding[key]?.waiting.append(done)
        } else {
            let tries = tries(key, report)
            guard !tries.isEmpty || canTell(key) else { return done(.failure(Self.notNow)) }
            makeRoom()
            search(key, tries, [done])
        }
        findAhead(report)
    }

    // the live program with the number's present code may still be compiled, and can say more about it then
    private func canTell(_ key: String) -> Bool {
        guard key.contains(":"), builder.compiler.isCompilingLive else { return true }
        return builder.programs.live?.code.changes(to: LiveCode(builder.code.texts()), fresh: true) != nil
    }

    // what was found when the example was made ready, while it is as it was then
    private func readyChanges() -> ReadyChanges? {
        guard let changes, let ready, builder.focus == nil, let shown = builder.shown, !shown.isExport else { return nil }
        let code = builder.code
        guard builder.values.allSatisfy({ code.latest.defaults[$0.key] == $0.value }) else { return nil }
        if original?.code != code.dates { original = (code.dates, code.texts() == ModelCode.texts(of: ready.original)) }
        return original?.same == true ? changes : nil
    }

    private static func answer(_ parts: [ChangedPart]?, _ waiting: [Done]) {
        for done in waiting { done(parts.map { .success($0) } ?? .failure(cannot)) }
    }

    // MARK: - several at once

    // a draft uses little more than one core
    private static var most: Int { max(1, min(6, ProcessInfo.processInfo.activeProcessorCount * 3 / 4)) }

    // stops one that nobody asked for yet, else the one asked for first
    private func makeRoom() {
        guard finding.count >= Self.most else { return }
        let other = finding.min { ($0.value.waiting.count, $0.value.turn) < ($1.value.waiting.count, $1.value.turn) }
        if let other { stop(other.key) }
    }

    private func findAhead(_ report: Report) {
        while finding.count < Self.most, !ahead.isEmpty {
            let key = ahead.removeFirst()
            guard found[key] == nil, finding[key] == nil, case let tries = tries(key, report), !tries.isEmpty else { continue }
            search(key, tries, [])
        }
    }

    private func tries(_ key: String, _ report: Report) -> [Nudged] {
        Nudged.tries(key, report, values: builder.values, texts: builder.code.texts(), live: builder.programs.live)
    }

    // MARK: - one size

    private func search(_ key: String, _ tries: [Nudged], _ waiting: [Done]) {
        turns += 1
        finding[key] = Search(turn: turns, waiting: waiting, folder: builder.previews.appendingPathComponent("nudge-\(turns)"), tries: tries)
        if plain == nil { buildPlain(builder.previews.appendingPathComponent("plain-\(turns)")) }
        tryNext(key)
    }

    private func buildPlain(_ folder: URL) {
        plain = (folder, nil)
        plain?.process = build(Nudged(values: builder.values), folder) { [self] built in
            guard plain?.folder == folder else { return }
            plain?.process = nil
            if built { for key in Array(finding.keys) { compare(key) } } else { forget(Self.cannotCompare) }
        }
    }

    private static let cannotCompare = Refusal(.impossible, "stopped")

    private func tryNext(_ key: String) {
        guard let search = finding[key] else { return }
        guard let next = search.tries.first else { return finished(key, nil) }
        finding[key]?.tries.removeFirst()
        finding[key]?.by = next.by
        let beside = plain.flatMap { $0.process == nil ? $0.folder : nil }
        finding[key]?.process = build(next, search.folder, beside: beside, isWaitedFor: !search.waiting.isEmpty) { [self] built in
            guard finding[key]?.turn == search.turn else { return }
            finding[key]?.process = nil
            finding[key]?.ready = built
            built ? compare(key) : tryNext(key)
        }
    }

    // done: whether it could be built
    private func build(_ asked: Nudged, _ folder: URL, beside: URL? = nil, isWaitedFor: Bool = true, _ done: @escaping @Sendable (Bool) -> Void) -> Process? {
        let process = Process(), programs = builder.programs, numbers = asked.numbers ?? programs.toldNumbers()
        let options = ["--draft"] + (beside.map { ["--beside", $0.path] } ?? [])
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // only what is isolated can show a change
            try programs.setProgram(of: process, .init(values: asked.values, folder: folder, numbers: numbers, only: builder.focus, options: options))
            if !isWaitedFor { process.qualityOfService = .utility }
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { [self] _ in
                queue.async { done(FileManager.default.fileExists(atPath: folder.appendingPathComponent("report.json").path)) }
            }
            try process.run()
            return process
        } catch {
            queue.async { done(false) }
            return nil
        }
    }

    // once both drafts are there
    private func compare(_ key: String) {
        guard let search = finding[key], search.ready, let plain, plain.process == nil else { return }
        finding[key]?.ready = false
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let parts = ChangedPart.find(plain.folder, search.folder, by: search.by)
            queue.async { [self] in
                guard finding[key]?.turn == search.turn else { return }
                finished(key, parts)
            }
        }
    }

    // nil: no number close to it can be built
    private func finished(_ key: String, _ parts: [ChangedPart]?) {
        guard let search = finding.removeValue(forKey: key) else { return }
        found.updateValue(parts, forKey: key)
        keepsFound = true
        Self.answer(parts, search.waiting)
        builder.removeLater(search.folder)
        if let report = builder.report { findAhead(report) }
        if finding.isEmpty || found.count % 8 == 0 { keep() }
    }

    private func stop(_ key: String, _ why: Refusal = Refusal(.notNow, "stopped")) {
        guard let old = finding.removeValue(forKey: key) else { return }
        old.process?.terminate()
        for done in old.waiting { done(.failure(why)) }
        builder.removeLater(old.folder)
    }

    // MARK: - when the model changes

    // what was found is of a model that is another now
    func forget(_ why: Refusal = Refusal(.notNow, "stopped")) {
        keep()
        for key in Array(finding.keys) { stop(key, why) }
        (ahead, found, kept) = ([], [:], nil)
        plain?.process?.terminate()
        if let folder = plain?.folder, folder != builder.shown?.folder { builder.removeLater(folder) }
        plain = nil
    }

    // the sizes the model was built with are in its code now: the same model, kept under another name
    func codeCaughtUp() { kept = nil }

    // a draft of the model as it is, so none has to be built for it
    func compare(with draft: URL) { if plain == nil { plain = (draft, nil) } }
    func uses(_ folder: URL) -> Bool { plain?.folder == folder }

    // MARK: - what was found before

    private func recall() {
        guard kept == nil, builder.focus == nil else { return }
        let folder = KeptChanges(builder)
        kept = folder
        guard let known = ReadyChanges(in: folder.folder) else { return }
        for key in known.keys where found[key] == nil {
            switch known.answer(key) {
            case .parts(let parts): found[key] = parts
            case .none: found.updateValue(nil, forKey: key)
            case .unknown: break
            }
        }
    }

    private func keep() {
        guard keepsFound, let kept else { return }
        keepsFound = false
        kept.write(found)
    }
}

// What was found is kept beside the builds, for when the model is the same again: opened another time, or a number put back.
// Its folder is named after all that the model is made from
private struct KeptChanges {
    let folder: URL

    private struct MadeFrom: Encodable {
        let texts: [String: String]
        let values: [String: Double]
        let files: [String: Date]
        let studio: String
    }

    init(_ builder: Builder) {
        let project = builder.project, code = builder.code, encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let made = MadeFrom(
            texts: code.texts(), values: builder.values.filter { code.latest.defaults[$0.key] != $0.value }, files: Self.otherFiles(project),
            studio: StudioLibrary(builder.programs.code2cad).version)
        let name = FileEdit.fingerprint((try? encoder.encode(made)) ?? Data()).prefix(24)
        folder = project.root.appendingPathComponent(".build/changes-\(project.module)/\(name)")
    }

    // that the model may read, such as a STEP file
    private static func otherFiles(_ project: Project) -> [String: Date] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        let all = FileManager.default.enumerator(at: project.folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        var files: [String: Date] = [:]
        while let file = all?.nextObject() as? URL {
            let values = try? file.resourceValues(forKeys: Set(keys)), name = file.lastPathComponent
            if builtFolders.contains(name) { all?.skipDescendants() }
            if values?.isRegularFile == true, file.pathExtension != "swift", !["code2cad.json", "simulation.json"].contains(name) {
                files[file.path] = values?.contentModificationDate
            }
        }
        return files
    }

    func write(_ found: [String: [ChangedPart]?]) {
        DispatchQueue.global(qos: .utility).async { [folder] in
            let files = FileManager.default, all = folder.deletingLastPathComponent()
            let part = all.appendingPathComponent("\(folder.lastPathComponent)-\(UUID().uuidString.prefix(8))")
            guard (try? ReadyChanges.write(found, to: part)) != nil else { return _ = try? files.removeItem(at: part) }
            try? files.removeItem(at: folder)
            try? files.moveItem(at: part, to: folder)
            Self.removeOldest(in: all)
        }
    }

    // keeps the latest ones, up to 50 MB for a project
    private static func removeOldest(in all: URL) {
        let files = FileManager.default
        let kept = ((try? files.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? []).map { ($0, modified($0) ?? .distantPast) }
        var room = 50_000_000
        for (n, (old, _)) in kept.sorted(by: { $0.1 > $1.1 }).enumerated() {
            let meshes = (try? files.contentsOfDirectory(at: old, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            room -= meshes.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            if n > 0, room < 0 { try? files.removeItem(at: old) }
        }
    }
}
