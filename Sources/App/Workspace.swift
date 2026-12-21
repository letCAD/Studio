import AppKit
import Code2CADCore
import Combine
import SwiftUI

// One window's model: which model of the folder is open, its sizes, the code being typed, and what is shown
@MainActor
final class Workspace: ObservableObject {
    struct Draft { var base, text: String }  // typed and not saved yet, from the file as it was

    let folder: URL  // what was opened: a model, or a folder holding several
    @Published private(set) var engine: Engine?
    @Published private(set) var choices: [Folder] = []  // the models, when the folder holds several
    @Published private(set) var problem: String?  // nothing to open here
    @Published var values: [String: Double] = [:]
    @Published var sliding = false
    @Published var file: String?  // shown in the editor
    @Published private(set) var drafts: [String: Draft] = [:]
    @Published var hidden: Set<String> = []
    @Published var selected: String?
    @Published var showCode = true
    @Published private(set) var resetToken = 0
    @Published private(set) var exporting = false
    @Published var notice: String?

    // worked out with Code2CADCore from the report and the code, as the server does for the browser page
    @Published private(set) var colors = ColorAssignment()
    @Published private(set) var places: [String: SizePlace] = [:]  // where each size's number is in the code
    @Published private(set) var reads: [String: [String]] = [:]  // layer: the sizes its code reads
    @Published var isolated: String?  // the layer shown alone: only its sizes are listed
    @Published var allSizes = false  // list every size even so

    // ⌥-click on the model: the edge rule for what was clicked goes into the rounding the caret is in
    @Published var caret = 0  // in the editor, UTF-16
    @Published private(set) var pickedEdges: [[SIMD3<Float>]] = []  // what the rule takes, in orange
    @Published private(set) var pickNote: (text: String, good: Bool)?
    private var pickSession: (file: String, line: Int?, part: String, points: [[Double]], call: Int?, at: [Int]?, text: String)?
    private var picks = 0

    // the section cut: the parts are cut along an axis, at an offset from the model's middle
    @Published var cutAxis: Int?  // 0, 1 or 2 for x, y or z
    @Published var cutAt = 0.5  // from 0 to 1 across the model
    @Published var cutFlipped = false

    // how near parts come: overlaps and parts nearer than the gap
    @Published var showFit = true
    @Published var gap: Double?  // the one set here, else the build's
    @Published var pickedFit: Int?  // in the build's list, drawn larger

    // what a size changes, in pink, while its row is hovered
    @Published private(set) var hovered: String?
    @Published private(set) var changes: [Engine.Change] = []
    @Published private(set) var changeNote: String?
    private var nudging: Task<Void, Never>?

    // the instant preview, drawn on the GPU while a slider moves and until the draft for its sizes is built
    @Published private(set) var sketch: Sketch?
    private var sketches = 0
    @Published var instant = true
    private var sketchable = true  // false when the model isn't written with Shapes, until the code changes
    private var sketching = false, sketchAgain = false

    private var forward: AnyCancellable?
    private var writing: Task<Void, Never>?  // slider values going into the code, a moment after they stop changing
    private var asked: [String: Double]?  // sizes sent to build and not shown yet: older reports don't move the sliders back

    init(folder: URL) {
        self.folder = folder.standardizedFileURL
    }

    // finds the model in the folder, as c2c does: reading Package.swift runs `swift package`, so not on the main thread
    func locate() {
        guard engine == nil, choices.isEmpty, problem == nil else { return }
        let folder = folder
        Task.detached {
            var found: URL?, several: [Folder] = [], problem: String?
            do {
                found = try Project.locate(folder)?.folder
                if found == nil { problem = "No Swift package with a model in or above \(folder.path)" }
            } catch {
                if let tree = modelTree(folder) { several = models(in: tree) } else { problem = "\(error)" }
            }
            // a folder above several models, like the package's: offered as a list, as the browser's tree does
            if found == nil, problem != nil, let tree = modelTree(folder) { (several, problem) = (models(in: tree), nil) }
            await MainActor.run { [several, problem, found] in
                if let found { self.open(found) } else { (self.choices, self.problem) = (several, problem) }
            }
        }
    }

    func open(_ model: URL) {
        engine?.stop()
        let engine = Engine(project: model)
        forward = engine.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        self.engine = engine
        drafts = [:]
        file = nil
        hidden = []
        engine.start()
        Running.add(engine)
    }

    func stop() {
        engine?.stop()
        if let engine { Running.remove(engine) }
    }

    var name: String { engine?.name ?? folder.lastPathComponent }

    // MARK: - sizes

    // the shared logic again, when the report, the code or its colours change
    func refreshShared() {
        guard let engine, let report = engine.report else { return }
        var texts: [String: String] = [:]
        for file in engine.files where file.name.hasSuffix(".swift") { texts[file.name] = file.text }
        let sizes = report.values.map { (key: $0.key, owner: $0.owner, field: $0.field) }
        let layers = report.layers.map { (label: $0.label, file: $0.file, find: $0.find) }
        let parts = (report.parts + report.references).map { (name: $0.name, json: $0.color, layer: $0.layer) }
        let hunks = Dictionary(engine.files.map { ($0.name, $0.git?.hunks ?? []) }, uniquingKeysWith: { a, _ in a })
        colors = ColorAssignment(marks: engine.state?.colors ?? [], parts: parts, layers: layers, sizes: sizes.map { ($0.key, $0.owner) })
        places = SizePlaces.find(texts: texts, sizes: sizes, hunks: hunks)
        reads = RelatedSizes.byLayer(texts: texts, layers: layers, sizes: sizes)
    }

    // a part's colour: a colour marked in the code, then code2cad.json's, then its layer's
    func color(of part: Report.Part) -> Int {
        let report = engine?.report
        if let key = colors.parts[part.name], let mark = engine?.state?.colors?.first(where: { $0.key == key }), let rgb = Int(mark.value.dropFirst(), radix: 16) { return rgb }
        return part.color ?? report?.layers.first { $0.label == part.layer }?.color ?? 0x8fa6bf
    }

    // a size's slider takes the colour of the layer whose struct declares it
    func color(ofSize key: String) -> Int? {
        guard let label = colors.sizes[key], let layer = engine?.report?.layers.first(where: { $0.label == label }) else { return nil }
        if let markKey = colors.layers[label], let mark = engine?.state?.colors?.first(where: { $0.key == markKey }), let rgb = Int(mark.value.dropFirst(), radix: 16) { return rgb }
        return layer.color
    }

    // while a layer is shown alone, only the sizes its code reads
    func listed(_ key: String) -> Bool {
        guard let isolated, !allSizes, let keys = reads[isolated] else { return true }
        return keys.contains(key)
    }

    // the value in the last commit, for the restore button
    func committed(_ value: Report.Value) -> Double { places[value.key]?.committed ?? value.standard }

    // the report's sizes, unless a slider is held
    func reportChanged() {
        refreshShared()
        if sketch != nil, let report = engine?.report, builtAsShown(report) { sketch = nil }
        guard let report = engine?.report, !sliding else { return }
        let built = Dictionary(report.values.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
        if let asked, asked != built { return }
        asked = nil
        values = built
        if file == nil { file = engine?.files.first { $0.name.hasPrefix("Model") }?.name ?? engine?.files.first?.name }
    }

    func set(_ key: String, _ value: Double, done: Bool) {
        values[key] = value
        asked = values
        engine?.build(values, now: done)
        sketchNow()
        if done { writeLater() }
    }

    // MARK: - instant preview

    // the report is for the sizes shown: the preview has done its job
    private func builtAsShown(_ report: Report) -> Bool { report.values.allSatisfy { values[$0.key] == $0.value } }

    // one at a time, the latest sizes next, as in the browser
    func sketchNow() {
        guard instant, sketchable, let engine else { return }
        if sketching { sketchAgain = true; return }
        sketching = true
        let standard = Dictionary((engine.report?.values ?? []).map { ($0.key, $0.standard) }, uniquingKeysWith: { a, _ in a })
        let asked = values.filter { standard[$0.key] != $0.value }
        Task {
            switch await engine.sketch(asked) {
            case .none: sketchable = false
            case .tree(let tree) where tree.error == nil:
                // shown even when the slider has moved on: it is newer than what is on screen, and the latest follows
                if let report = engine.report, builtAsShown(report) { break }
                sketches += 1
                sketch = Sketch(id: sketches, tree: tree)
            default: break
            }
            sketching = false
            if sketchAgain { sketchAgain = false; sketchNow() }
        }
    }

    func hideSketch() { sketch = nil }

    // a slider held, then let go: its last value is built at once, and the report's sizes are shown again after
    func slide(_ held: Bool) {
        sliding = held
        if !held { asked = values; engine?.build(values, now: true); writeLater() }
    }

    // a size let go of goes into its Swift file, so git sees it, as in the browser; not into a file being typed in
    private func writeLater() {
        writing?.cancel()
        writing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled, !self.sliding, let engine = self.engine, let report = engine.report else { return }
            let standard = Dictionary(report.values.map { ($0.key, $0.standard) }, uniquingKeysWith: { a, _ in a })
            let edits = SizePlaces.unsaved(values: self.values, standard: standard, places: self.places).filter { self.drafts[$0.file] == nil }
            guard !edits.isEmpty else { return }
            if await engine.write(edits) { self.refreshShared() } else { self.notice = "The sizes could not be written into the code: it changed meanwhile" }
        }
    }

    // every size back to the last commit, as the browser's Reset
    func resetSizes() {
        guard let report = engine?.report else { return }
        for value in report.values { values[value.key] = committed(value) }
        asked = values
        engine?.build(values, now: true)
        writeLater()
    }

    func rebuild() { asked = values; engine?.build(values, now: true) }

    func resetCamera() { resetToken += 1 }

    // MARK: - picking edges

    // ⌥-click: point is where the part was clicked, in the model's millimetres; reach how far from it an edge still counts
    func pick(part: String, point: SIMD3<Double>, reach: Double, adding: Bool) {
        guard let engine else { return }
        guard let file, engine.files.contains(where: { $0.name == file }) else {
            return pickNote = ("Click in your code first: in a .rounded or .chamfered call, or where the rule should go", false)
        }
        let text = self.text(file)
        let call = EdgeRules.call(in: text, at: caret)
        let line = call?.line
        let session = pickSession
        var same = false
        if adding, let session, session.file == file, session.part == part, session.line == line {
            same = call == nil || session.call == call?.start
        }
        // the program was made from the saved file: only the rule written here may differ from it
        let saved = engine.files.first { $0.name == file }?.text
        if text != saved && !(same || (session?.file == file && session?.text == text)) {
            return pickNote = ("Save \(file) first (⌘S), the model is built from the saved code", false)
        }
        let p = [point.x, point.y, point.z]
        if same {
            pickSession!.points.append(p)
        } else {
            let at: [Int]? = call == nil ? [caret, caret] : nil
            pickSession = (file: file, line: line, part: part, points: [p], call: call?.start, at: at, text: text)
        }
        let points = pickSession!.points
        picks += 1
        let turn = picks
        pickNote = ("Finding the edge\(points.count > 1 ? "s" : "")…", true)
        let at = call != nil ? "\(file), line \(line!)" : "the \(part.replacingOccurrences(of: "_", with: " ")) part"
        let request = Engine.PickRequest(values: values, pick: .init(file: call != nil ? file : nil, line: line, part: part, points: points, reach: reach))
        Task {
            let result = await engine.pick(request)
            guard turn == self.picks else { return }
            switch result {
            case .offline: pickNote = ("The builder isn't running", false)
            case .busy: pickNote = ("Wait for the code to compile, then click again", false)
            case .failed: pickNote = ("Could not find the edges at \(at)", false)
            case .answer(let answer):
                if let error = answer.error { return pickNote = (error, false) }
                guard let rule = answer.rule else { return pickNote = ("Could not find the edges at \(at)", false) }
                pickedEdges = (answer.edges ?? []).map { $0.map { SIMD3(Float($0[0]), Float($0[1]), Float($0[2])) } }
                write(rule, in: file)
                let what = answer.picked == "face" ? "the edges round that face" : answer.picked == "edges" ? "those edges" : "that edge"
                let count = answer.count ?? 0
                let stable = answer.stable ?? true
                pickNote = ("\(count) edge\(count == 1 ? "" : "s"): \(rule)\(stable ? "" : " (no rule fits, this one is by position and may miss when sizes change: tag the solid with .tagged(\"name\") for one that follows it)"). Taken for \(what) at \(at). ⇧⌥-click adds edges, ⌘S saves.", stable)
            }
        }
    }

    // into the call's `edges:`, or at the caret, where Code2CADCore's EdgeRules says
    private func write(_ rule: String, in file: String) {
        guard let session = pickSession else { return }
        let text = self.text(file)
        let change = EdgeRules.edit(text, rule: rule, call: session.call, selection: session.at ?? [caret, caret])
        var units = Array(text.utf16)
        units.replaceSubrange(min(change.from, units.count)..<min(change.to, units.count), with: Array(change.insert.utf16))
        let new = String(decoding: units, as: UTF16.self)
        edit(file, new)
        pickSession?.text = new
        if !change.inCall { pickSession?.at = [change.from, change.from + change.insert.utf16.count] }
        caret = change.from + change.insert.utf16.count
    }

    func clearPick() {
        pickedEdges = []
        pickNote = nil
        pickSession = nil
    }

    // MARK: - what a size changes

    // hovering a size's row: a draft with it nudged, and the surfaces that moved, as the browser's eye shows
    func hover(_ key: String?) {
        guard key != hovered else { return }
        hovered = key
        nudging?.cancel()
        changes = []
        changeNote = key == nil ? nil : "Finding what it changes…"
        guard let key, let engine else { return }
        nudging = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)  // not for rows only passed over
            guard !Task.isCancelled else { return }
            let result = await engine.nudge(key)
            guard !Task.isCancelled, hovered == key else { return }
            switch result {
            case .changes(let found):
                changes = found
                let layers = Array(NSOrderedSet(array: found.compactMap { c in engine.report?.parts.first { $0.name == c.name }?.layer ?? c.name })) as? [String] ?? []
                changeNote = found.isEmpty ? "Doesn't change the shape right now" : "\(found[0].moves ? "Moves" : "Changes"): \(layers.joined(separator: ", "))"
            case .restart: changeNote = "Restart the viewer to see what it changes"
            case .failed: changeNote = "Couldn't find what it changes"
            case .notNow: changeNote = nil
            }
        }
    }

    // MARK: - fit

    var fitSummary: FitList.Summary? {
        guard let clearance = engine?.report?.clearance else { return nil }
        return FitList.summary(clearance.fits, gap: gap, buildGap: clearance.gap, reach: clearance.reach)
    }

    // MARK: - code

    func text(_ name: String) -> String {
        drafts[name]?.text ?? engine?.files.first { $0.name == name }?.text ?? ""
    }

    func edit(_ name: String, _ text: String) {
        guard let saved = engine?.files.first(where: { $0.name == name })?.text else { return }
        let base = drafts[name]?.base ?? saved
        drafts[name] = text == base ? nil : Draft(base: base, text: text)
    }

    var unsaved: Bool { !drafts.isEmpty }

    // ⌘S: every file typed in; the server compiles the code and rebuilds, as when it's saved from another editor
    func save() {
        guard let engine else { return }
        let drafts = drafts
        asked = nil  // the code may change the sizes: show what it builds
        sketchable = true  // the code may be written with Shapes now
        Task {
            for (name, draft) in drafts {
                if await engine.save(name, old: draft.base, new: draft.text) {
                    if self.drafts[name]?.text == draft.text { self.drafts[name] = nil }
                } else {
                    notice = "\(name) changed on disk since you started typing. Copy your change, then reopen the file."
                }
            }
        }
    }

    func revert() {
        if let file { drafts[file] = nil }
    }

    // MARK: - Mac integration

    func openInBrowser() {
        if let url = engine?.url { NSWorkspace.shared.open(url) }
    }

    func openInXcode() {
        guard let root = packageRoot(of: engine?.project ?? folder) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        if let xcode = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode") {
            NSWorkspace.shared.open([root.appendingPathComponent("Package.swift")], withApplicationAt: xcode, configuration: configuration)
        } else {
            NSWorkspace.shared.open(root.appendingPathComponent("Package.swift"))
        }
    }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([engine?.project ?? folder])
    }

    // every part as STL and STEP, with the checks: `c2c build` into a folder you choose, then shown in Finder
    func exportAll() {
        guard let model = engine?.project, let command = Paths.command, !exporting else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose a folder for the STL and STEP files"
        panel.directoryURL = model
        guard panel.runModal() == .OK, let out = panel.url else { return }
        exporting = true
        let values = values
        Task.detached {
            // the sizes shown, as a params file
            let params = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-export-\(UUID().uuidString).json")
            try? JSONEncoder().encode(values).write(to: params)
            let (status, output) = Self.run(command, ["build", model.path, out.path, "--params", params.path])
            try? FileManager.default.removeItem(at: params)
            await MainActor.run {
                self.exporting = false
                if status == 0 {
                    NSWorkspace.shared.activateFileViewerSelecting([out])
                } else {
                    self.notice = "Export: " + (output.split(separator: "\n").last { $0.contains("PROBLEMS") || $0.contains("FAILED") || $0.contains("error") }.map(String.init) ?? "c2c build failed")
                }
            }
        }
    }

    nonisolated private static func run(_ command: URL, _ arguments: [String]) -> (Int32, String) {
        let process = Process()
        process.executableURL = command
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["CODE2CAD_HOME"] = environment["CODE2CAD_HOME"] ?? Paths.home.path
        environment["PATH"] = (environment["PATH"].map { $0 + ":" } ?? "") + "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return (1, "could not start c2c") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    // one part, from the exact model the viewer shows
    func export(_ part: Report.Part, step: Bool) {
        guard let engine, let base = engine.state?.base, let url = engine.url, engine.report?.draft == false else { return }
        let file = step ? part.file.replacingOccurrences(of: ".stl", with: ".step") : part.file
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(part.name).\(step ? "step" : "stl")"
        guard panel.runModal() == .OK, let target = panel.url else { return }
        Task {
            guard let (data, response) = try? await URLSession.shared.data(from: url.appendingPathComponent(base + file)),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { notice = "Could not export \(part.name)"; return }
            do { try data.write(to: target, options: .atomic) } catch { notice = "Could not write \(target.path): \(error.localizedDescription)" }
        }
    }
}

// the c2c processes of open windows, stopped when the app quits
@MainActor
enum Running {
    private static var engines: [ObjectIdentifier: Engine] = [:]
    static func add(_ engine: Engine) { engines[ObjectIdentifier(engine)] = engine }
    static func remove(_ engine: Engine) { engines[ObjectIdentifier(engine)] = nil }
    static func stopAll() { engines.values.forEach { $0.stop() }; engines = [:] }
}

// a preview to show, numbered so the view redraws only for a new one
struct Sketch: Equatable {
    let id: Int
    let tree: SketchTree
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}
