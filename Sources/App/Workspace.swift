import AppKit
import StudioCore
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
    @Published var showSide = UserDefaults.standard.object(forKey: "code2cad.side-panel") as? Bool ?? true { didSet { UserDefaults.standard.set(showSide, forKey: "code2cad.side-panel") } }
    @Published var showSettings = false
    @Published private(set) var resetToken = 0
    @Published private(set) var exporting = false
    var askTarget: (String) -> URL? = { name in  // where to save it
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        return panel.runModal() == .OK ? panel.url : nil
    }
    @Published var notice: String?

    // worked out with StudioCore from the report and the code, as the server does for the browser page
    @Published private(set) var colors = ColorAssignment()
    @Published private(set) var places: [String: SizePlace] = [:]  // where each size's number is in the code
    private(set) var lets: [String: ConstantMark] = [:]  // the numbers in a `let`, as the code has them now
    @Published private(set) var templates: [Template] = []  // the named versions of a solid in the code
    @Published private var templatesChosen: [String: String] = [:]  // type: the one chosen last
    @Published private(set) var reads: [String: [String]] = [:]  // layer: the sizes its code reads
    @Published private(set) var isolated: String?  // the layer shown alone, or the one of the part shown alone: only its sizes are listed
    @Published private(set) var isolatedPart: String?  // the part shown alone
    @Published var layersSet: [String: Bool] = [:]  // layers switched on or off with their eye, else as code2cad.json says
    @Published var layerClear: [String: Double] = [:]  // how see-through each layer is, 0 to 1
    @Published var seeThrough = 0.0  // every part, the Opacity slider
    @Published var explode = 0.0  // 0 together, 1 at full spread
    @Published var live = true  // a change builds at once; off, only Rebuild does
    @Published private(set) var look: Sight?  // a named view asked for, or a face to draw on
    @Published private(set) var reveal: (token: Int, file: String, line: Int?, find: String?, quiet: Bool)?  // code to show in the editor
    @Published private(set) var folders: FolderTree?
    @Published private(set) var otherFile: (path: String, text: String)?  // a file outside the model, read-only
    var tokens = 0
    @Published var allSizes = false  // list every size even so

    // ⌥-click on the model: the edge rule for what was clicked goes into the rounding the caret is in
    @Published var caret = 0  // in the editor, UTF-16
    @Published private(set) var pickedEdges: [[SIMD3<Float>]] = []  // what the rule takes, in orange
    @Published private(set) var pickNote: (text: String, good: Bool)?
    private var pickSession: (file: String, line: Int?, part: String, points: [[Double]], call: Int, text: String)?
    private var picks = 0

    // the section cut: the parts are cut along an axis, at an offset from the model's middle
    @Published var cutAxis: Int?  // 0, 1 or 2 for x, y or z
    @Published var cutAt = 0.5  // from 0 to 1 across the model
    @Published var cutFlipped = false

    // how near parts come: overlaps and parts nearer than the gap
    @Published var gap: Double?  // the one set here, else the build's
    @Published var pickedFit: Int?  // in the build's list, drawn larger

    // what a size changes, in pink, while its row is hovered
    @Published private(set) var hovered: String?
    @Published private(set) var changes: [Engine.Change] = []
    @Published private(set) var changeNote: String?
    private var nudging: Task<Void, Never>?

    // the instant preview, drawn on the GPU while a slider moves or a number in the code changes, until the draft for it is built
    @Published private(set) var sketch: Sketch?
    private var sketches = 0
    @Published var checks = UserDefaults.standard.object(forKey: "code2cad.checks") as? Bool ?? true { didSet { UserDefaults.standard.set(checks, forKey: "code2cad.checks") } }
    @Published var instant = true
    private var sketchable = true  // false when the model isn't written with LetCAD, until the code changes
    private var sketching = false, sketchAgain = false, sketchAgainTyped = true
    private var trying: [String: String] = [:]  // files with a constant that is being pulled on the model
    @Published private(set) var typedShown = false  // it has numbers typed and not saved, which no build has

    // Xcode's completion: SourceKit-LSP on the model's package, started the first time the code asks
    private var sourceKit: SourceKit?
    private var sources: URL?  // the model's Swift files, where the editor's files are
    private var sourceKitFailed = false

    let names = SizeNames()  // the sizes named on the model
    let edges = EdgeTool()  // chamfers, roundings and hollows made on it
    let hole = HoleTool()  // and holes
    let push = PushTool()  // and faces pulled out or pushed in
    let draw = SketchTool()  // and what is drawn on a face, extruded
    let flat = FlatTool()  // the 2D sketches in place of the model
    let move = MoveTool()  // and whole parts, somewhere else
    let repeater = RepeatTool()  // or in a pattern
    let measure = MeasureTool()
    let exploder = Exploder()
    private var apart: (id: String, by: [String: SIMD3<Double>])?  // of the model shown, see goes
    let ask = AskTool()  // a part or a change in words
    let tests = TestTool()  // how far a part bends
    let steps = StepsTool()  // what a part's code does, and the part as it was after one of them
    private var forward: AnyCancellable?
    private var written: [String: Double] = [:]  // sizes in the code that the program isn't compiled with yet: one may go back to what that has
    private var writing: Task<Void, Never>?  // slider values going into the code, a moment after they stop changing
    private var queue: Task<Void, Never>?  // the changes to the code made with the sliders, the colours and ⌘Z, one after the other
    private enum Step { case numbers([NumberEdit]), parts(PartsStep), lines(CodeEdit) }
    private var done: [Step] = [], undone: [Step] = []  // for ⌘Z and ⇧⌘Z: what was written in one go
    private var followed: [(since: String?, step: PartsStep, back: Bool)] = []  // parts with another name, until the model has it
    struct Shift { let id: Int, parts: [String], by: SIMD3<Double>; var on: Set<String>? }  // on: the models without it, nil until it is written
    @Published var shifts: [Shift] = []
    var coming: String?  // a part just added, selected once it is built
    @Published var naming: NameAsked?
    private var built: String?  // the report known last
    private var asked: [String: Double]?  // sizes sent to build and not shown yet: older reports don't move the sliders back

    init(folder: URL) {
        self.folder = folder.standardizedFileURL
        names.follow(self)
        edges.follow(self)
        hole.follow(self)
        push.follow(self)
        draw.follow(self)
        move.follow(self)
        repeater.follow(self)
        measure.follow(self)
        exploder.follow(self)
        steps.follow(self)
        flat.follow(self)
        ask.follow(self)
        tests.follow(self)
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
        steps.reset()
        flat.reset()
        ask.reset()
        tests.reset()
        let engine = Engine(project: model)
        forward = engine.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        self.engine = engine
        drafts = [:]
        (done, undone, followed, coming) = ([], [], [], nil)  // they belong to the model's files
        templates = []
        templatesChosen = [:]
        file = nil
        hidden = []
        isolated = nil
        isolatedPart = nil
        layersSet = [:]
        folders = nil
        otherFile = nil
        exploder.reset()
        shifts = []
        engine.start()
        Running.add(engine)
        Task { await sourceKit?.stop() }
        sourceKit = nil
        sourceKitFailed = false
        if let project = try? Project.locate(model) {
            sources = project.sources
            sourceKit = SourceKit(executable: URL(fileURLWithPath: "/usr/bin/xcrun"), arguments: ["sourcekit-lsp"], root: project.root)
        }
    }

    func stop() {
        let kit = sourceKit
        Task { await kit?.stop() }
        names.stop()
        ask.reset()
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
        let paints = Dictionary((report.parts + report.references).compactMap { part in part.paint.map { (part.name, $0) } }, uniquingKeysWith: { a, _ in a })
        colors = ColorAssignment(marks: engine.state?.colors ?? [], parts: parts, layers: layers, sizes: sizes.map { ($0.key, $0.owner) }, paints: paints)
        places = SizePlaces.find(texts: texts, sizes: sizes, hunks: hunks)
        lets = Dictionary(scanSizes(texts).lets.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        reads = RelatedSizes.byLayer(texts: texts, layers: layers, sizes: sizes)
        let found = places
        templates = TemplateCode.find(in: texts, sizes: report.values.map {
            TemplateCode.Size(key: $0.key, owner: $0.owner, field: $0.field, min: $0.min, max: $0.max, choices: $0.choices, isWhole: $0.whole == true, cases: found[$0.key]?.cases)
        })
    }

    // a part's colour: one written in the code, then code2cad.json's, then its layer's
    func color(of part: Report.Part) -> Int {
        colors.color(ofPart: part.name, json: part.color, layer: part.layer, marks: engine?.state?.colors ?? [],
                     layers: (engine?.report?.layers ?? []).map { ($0.label, $0.color) })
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
        if folders == nil { loadFolders() }
        ask.modelChanged(isNew: engine?.report?.id != built)
        tests.modelIsNew(engine?.report?.id != built)
        built = engine?.report?.id
        shifts.removeAll { $0.on.map { !$0.contains(built ?? "") && !$0.contains(engine?.state?.report?.id ?? "") } ?? false }
        tools.forEach { $0.modelChanged() }
        steps.modelChanged()
        flat.changed()
        defer { if sketch != nil, !typedShown, let report = engine?.report, builtAsShown(report) { sketch = nil } }
        while let next = followed.first, next.since != engine?.report?.id {
            followed.removeFirst()
            follow(next.step, back: next.back)
        }
        if let part = coming, let report = engine?.report, (report.parts + report.references).contains(where: { $0.name == part }) { (selected, coming) = (part, nil) }
        guard let report = engine?.report, !sliding else { return }
        for value in report.values where value.standard == written[value.key] { written[value.key] = nil }
        let built = Dictionary(report.values.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
        if let asked, asked != built { return }
        asked = nil
        values = built
        if file == nil { file = engine?.files.first { $0.name.hasPrefix("Model") }?.name ?? engine?.files.first?.name }
    }

    func set(_ key: String, _ value: Double, done: Bool) {
        values[key] = value
        asked = values
        ask.hide()
        if live { engine?.build(values, now: done) }
        sketchNow()
        if done { writeLater() }
    }

    // MARK: - instant preview

    // the report is for the sizes and the code shown: the preview has done its job
    private func builtAsShown(_ report: Report) -> Bool { engine?.state?.current != false && report.values.allSatisfy { values[$0.key] == $0.value } }

    // one at a time, the latest sizes next, as in the browser. typed: asked for by a change in the code, so an answer
    // without it isn't shown: the change needs a compile, or isn't finished
    func sketchNow(typed: Bool = false) {
        if flat.isOpen { flat.changed() }
        guard steps.shown == nil else { return steps.ask() }  // built instead, which takes no longer
        guard instant, sketchable, let engine else { return }
        if sketching { (sketchAgain, sketchAgainTyped) = (true, sketchAgainTyped && typed); return }
        sketching = true
        let asked = otherSizes
        Task {
            switch await engine.sketch(asked, drafts: shownDrafts) {
            case .none: sketchable = false
            case .tree(let tree) where tree.error == nil:
                // shown even when the slider has moved on: it is newer than what is on screen, and the latest follows
                if typed, tree.code == "older" { break }
                typedShown = tree.code == "typed" && (unsaved || !trying.isEmpty)
                if !typedShown, tree.code != "saved", let report = engine.report, builtAsShown(report) { sketch = nil; break }
                sketches += 1
                sketch = Sketch(id: sketches, tree: tree)
            default: break
            }
            sketching = false
            if sketchAgain {
                let typed = sketchAgainTyped
                (sketchAgain, sketchAgainTyped) = (false, true)
                sketchNow(typed: typed)
            }
        }
    }

    // the sizes that aren't as the code has them, and the files typed in, with a number that is being pulled
    var otherSizes: [String: Double] {
        let standard = Dictionary((engine?.report?.values ?? []).map { ($0.key, $0.standard) }, uniquingKeysWith: { a, _ in a })
        return values.filter { standard[$0.key] != $0.value }
    }
    var shownDrafts: [String: String] { drafts.mapValues(\.text).merging(trying) { $1 } }

    func hideSketch() { sketch = nil; typedShown = false }

    // a file changed, here or in another editor: when only numbers did, the preview shows them while the code compiles
    func codeChanged() {
        sketchable = true  // the code may be written with LetCAD now
        steps.codeChanged()
        move.codeChanged()
        if engine?.report != nil { sketchNow(typed: true) }
    }

    // the last good model is shown again
    func buildFailed() {
        if !typedShown { sketch = nil }
        push.buildFailed()
        ask.buildFailed()
    }

    // a slider held, then let go: its last value is built at once, and the report's sizes are shown again after
    func slide(_ held: Bool) {
        sliding = held
        if !held { asked = values; if live { engine?.build(values, now: true) }; writeLater() }
    }

    // a size let go of goes into its Swift file, so git sees it, as in the browser; not into a file being typed in
    private func writeLater() {
        writing?.cancel()
        writing = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled else { return }
            self.inOrder { await self.writeSizes() }
        }
    }

    private func writeSizes() async {
        guard !sliding, let engine, let report = engine.report else { return }
        let standard = Dictionary(report.values.map { ($0.key, $0.standard) }, uniquingKeysWith: { a, _ in a }).merging(written) { $1 }
        let edits = SizePlaces.unsaved(values: values, standard: standard, places: places).filter { drafts[$0.file] == nil }
        guard !edits.isEmpty else { return }
        let sizes = edits.flatMap { edit in places.filter { ($1.file, $1.line, $1.column) == (edit.file, edit.line, edit.column) }.map { ($0.key, $0.value.value(edit.new)) } }
        if await write(edits) { sizes.forEach { written[$0] = $1 }; refreshShared() } else { notice = "The sizes could not be written into the code: it changed meanwhile" }
    }

    // a constant, `let gap = 1`, with another number: shown while it is pulled on the model, and written
    func constant(_ key: String, _ value: Double) -> NumberEdit? {
        guard let mark = lets[key], let (column, old) = mark.place(in: text(mark.file)), Double(old) == mark.value else { return nil }
        return number(old, value, file: mark.file, line: mark.line, column: column)
    }

    // and any number of the code, while it is still there
    func number(_ old: String, _ value: Double, file: String, line: Int, column: Int) -> NumberEdit? {
        let new = numberText(value), edit = NumberEdit(file: file, line: line, column: column, old: old, new: old.contains(".") && !new.contains(".") ? new + ".0" : new)
        return edit.made(in: text(file)) == nil ? nil : edit
    }

    func tryNumber(_ edit: NumberEdit?) {
        trying = [:]
        if let edit, let text = edit.made(in: text(edit.file)) { trying = [edit.file: text] }
        sketchNow(typed: true)
    }

    func tryConstant(_ key: String, _ value: Double?) { tryNumber(value.flatMap { constant(key, $0) }) }
    func writeConstant(_ key: String, _ value: Double) { writeNumber { self.constant(key, value) } }

    func writeNumber(_ edit: @escaping @MainActor () -> NumberEdit?) {
        inOrder { [self] in
            defer { trying = [:] }
            guard let edit = edit(), await write([edit]) else { return notice = "The number could not be written into the code: it changed meanwhile" }
            refreshShared()
        }
    }

    // what is typed and not saved has other numbers than the model that is shown
    func savedForNames() -> Bool {
        guard unsaved else { return true }
        notice = "Save or revert what you typed in the code first"
        return false
    }

    @discardableResult
    func inOrder(_ work: @escaping () async -> Void) -> Task<Void, Never> {
        let before = queue
        let next = Task {
            await before?.value
            await work()
        }
        queue = next
        return next
    }

    // MARK: - undo

    // one step of ⌘Z
    private func write(_ edits: [NumberEdit]) async -> Bool {
        guard let engine, await engine.write(edits) else { return false }
        remember(.numbers(edits))
        return true
    }

    // ⌘Z and ⇧⌘Z: the numbers and colours go back in the code, and the sliders and the model follow it
    func step(back: Bool) {
        inOrder { [self] in
            writing?.cancel()
            await writeSizes()  // of a slider let go of just now
            await tests.allSaved()
            guard !sliding, let step = back ? done.last : undone.last else { return }
            let files: [String] = switch step {
            case .numbers(let edits): edits.map(\.file)
            case .lines(let edit): [edit.file]
            case .parts(let step): step.edits.flatMap { [$0.file, $0.to ?? $0.file] }.map { ($0 as NSString).lastPathComponent }
            }
            if let file = files.first(where: { drafts[$0] != nil }) { return notice = "Save or revert what you typed in \(file) first" }
            let problem = switch step {
            case .numbers(let edits): await stepNumbers(edits, back: back)
            case .lines(let edit): await stepLines(edit, back: back)
            case .parts(let step): await stepParts(step, back: back)
            }
            if back { done.removeLast() } else { undone.removeLast() }
            if let problem { return notice = "Not \(back ? "undone" : "redone"): \(problem)" }
            if back { undone.append(step) } else { done.append(step) }
        }
    }

    // these give what is wrong, or nothing
    private func stepNumbers(_ step: [NumberEdit], back: Bool) async -> String? {
        let edits = back ? step.map { NumberEdit(file: $0.file, line: $0.line, column: $0.column, old: $0.new, new: $0.old) } : step
        guard let engine, await engine.write(edits) else { return "the code changed in the meantime" }
        for edit in edits {
            for (key, place) in places where (place.file, place.line, place.column) == (edit.file, edit.line, edit.column) { values[key] = place.value(edit.new) }
        }
        asked = values
        refreshShared()
        sketchNow()
        return nil
    }

    private func stepLines(_ step: CodeEdit, back: Bool) async -> String? {
        var edit = step
        if back { (edit.remove, edit.insert) = (step.insert, step.remove) }
        guard let engine, await engine.send(edit, to: "/lines") == nil else { return "the code changed in the meantime" }
        tests.undone()
        await engine.reload()
        refreshShared()
        return nil
    }

    private func stepParts(_ step: PartsStep, back: Bool) async -> String? {
        guard let engine else { return nil }
        let parts = back ? Dictionary(step.parts.map { ($1, $0) }, uniquingKeysWith: { a, _ in a }) : step.parts
        if let wrote = step.step { steps.stepping(wrote, back: back) }
        if let problem = await engine.send(EditsAsked(edits: step.edits, parts: parts, back: back), to: "/edits") {
            steps.wroteNothing()
            return problem
        }
        namesChange(step, back: back)
        if let id = step.asked { ask.moved(id, isIn: !back) }
        // the file shown has its other name, or is gone
        if let edit = step.edits.first(where: { ((back ? $0.to ?? $0.file : $0.file) as NSString).lastPathComponent == file }) {
            file = ((back ? edit.file : edit.to ?? edit.file) as NSString).lastPathComponent
        }
        await engine.reload()
        moved(step, back: back)
        if !engine.files.contains(where: { $0.name == file }) { file = engine.files.first?.name }
        refreshShared()
        loadFolders()
        return nil
    }

    // a change to the parts was written
    func remember(_ step: PartsStep) {
        remember(.parts(step))
        namesChange(step, back: false)
    }

    func remember(_ edit: CodeEdit) { remember(.lines(edit)) }

    private func remember(_ step: Step) {
        done = (done + [step]).suffix(100)
        undone = []
    }

    private func namesChange(_ step: PartsStep, back: Bool) {
        asked = nil  // the sizes can have other names too: show what it builds
        guard !step.parts.isEmpty else { return }
        followed.append((engine?.report?.id, step, back))
        tests.renamed(back ? Dictionary(step.parts.map { ($1, $0) }, uniquingKeysWith: { a, _ in a }) : step.parts)
    }

    var templateMenus: [TemplateMenu] {
        let labels = Dictionary((engine?.report?.values ?? []).map { ($0.key, $0.label) }, uniquingKeysWith: { a, _ in a })
        return TemplateMenu.all(templates, values: values, chosen: templatesChosen, labels: labels)
    }

    // its values on the sliders, all in one build, to go on from there
    func choose(_ template: Template) {
        guard template.problem == nil else { return }
        templatesChosen[template.owner] = template.name
        values.merge(template.values) { _, new in new }
        asked = values
        if live { engine?.build(values, now: true) }
        sketchNow()
        writeLater()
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
        // anywhere else the rule would only break the code
        guard let file, engine.files.contains(where: { $0.name == file }), let call = EdgeRules.call(in: self.text(file), at: caret) else {
            return pickNote = ("Click in a .fillet or .chamfer in the code first, then ⌥-click the edges it should take", false)
        }
        let text = self.text(file)
        let line = call.line
        let session = pickSession
        var same = false
        if adding, let session, session.file == file, session.part == part, session.line == line {
            same = session.call == call.start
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
            pickSession = (file: file, line: line, part: part, points: [p], call: call.start, text: text)
        }
        let points = pickSession!.points
        picks += 1
        let turn = picks
        pickNote = ("Finding the edge\(points.count > 1 ? "s" : "")…", true)
        let at = "\(file), line \(line)"
        let request = Engine.PickRequest(values: values, pick: .init(file: file, line: line, part: part, points: points, reach: reach), at: steps.at(part))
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

    // into the call's `edges:`, where StudioCore's EdgeRules says
    private func write(_ rule: String, in file: String) {
        guard let session = pickSession else { return }
        let text = self.text(file)
        let change = EdgeRules.edit(text, rule: rule, call: session.call, selection: [caret, caret])
        var units = Array(text.utf16)
        units.replaceSubrange(min(change.from, units.count)..<min(change.to, units.count), with: Array(change.insert.utf16))
        let new = String(decoding: units, as: UTF16.self)
        edit(file, new)
        pickSession?.text = new
        caret = change.from + change.insert.utf16.count
    }

    // in a word or two along the bottom, for a while
    func say(_ text: String, good: Bool = true) {
        picks += 1
        let turn = picks
        pickNote = (text, good)
        Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if turn == picks { pickNote = nil }
        }
    }

    // a click on a surface: the step whose line made it
    func findStep(of part: String, at point: SIMD3<Double>) {
        guard let engine, let label = engine.report.flatMap({ ($0.parts + $0.references).first { $0.name == part }?.layer }) else { return }
        steps.select(label)
        picks += 1
        let turn = picks
        Task {
            let asked = Engine.PickRequest(values: values, pick: .init(file: nil, line: nil, part: part, points: [[point.x, point.y, point.z]], reach: 0.5, makes: true), at: steps.at(part))
            guard case .answer(let answer) = await engine.pick(asked), turn == picks, selected == part, answer.error == nil, let file = answer.file, let line = answer.line,
                  engine.files.contains(where: { $0.name == file }) else { return }
            if showCode { revealCode(file, line: line - 1, quiet: true) }
            steps.show(file, line: line, in: label)
        }
    }

    // a part is shown at one of its steps, where only some tools can write
    func stepping() {
        ask.hide()
        tests.hideResult()
        tools.filter { $0.whole != nil }.forEach { $0.stop() }
        if !steps.allows() { tools.filter { !$0.looks }.forEach { $0.stop() } }
        clearPick()
        hideSketch()
        hover(nil)
    }

    // a suggested part takes the place of the model
    func lookAtSuggested() {
        tests.hideResult()
        lookAtOther()
    }

    // or a bent one
    func lookAtOther() {
        if tests.drawing != nil { ask.hide(); selected = nil }
        tools.forEach { $0.stop() }
        steps.now()
        clearPick()
        hideSketch()
        hover(nil)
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

    // what the checks found, hidden by a switch in the settings: what is wrong with the build, and what it has to meet
    var problems: [String] { let all = engine?.report?.problems ?? []; return checks ? all : RequirementText.unchecked(all) }
    var requirements: [Report.Requirement] { (engine?.report?.requirements ?? []).filter { checks || $0.check == nil } }

    var fitSummary: FitList.Summary? {
        guard checks, let clearance = engine?.report?.clearance else { return nil }
        return FitList.summary(clearance.fits, gap: gap, buildGap: clearance.gap, reach: clearance.reach)
    }

    // MARK: - what is shown

    // a part is shown when it is the one isolated, or in the layer isolated, else when neither it nor its layer is switched off
    func seen(_ part: Report.Part) -> Bool {
        if let isolatedPart { return part.name == isolatedPart }
        if let isolated { return part.layer == isolated }
        return isOn(part.layer) && !hidden.contains(part.name)
    }

    func isOn(_ layer: String) -> Bool { layersSet[layer] ?? engine?.report?.layers.first { $0.label == layer }?.visible ?? true }

    var hiddenParts: Set<String> {
        guard let report = engine?.report else { return [] }
        return Set((report.parts + report.references).filter { !seen($0) }.map(\.name))
    }

    // one layer or one part alone, or everything again; while isolated, builds make only what is shown, as in the browser
    func isolate(layer: String? = nil, part: String? = nil) {
        let again = (layer != nil && layer == isolated && isolatedPart == nil) || (part != nil && part == isolatedPart)
        guard let report = engine?.report, !again, layer != nil || part != nil else {
            isolated = nil
            isolatedPart = nil
            engine?.focus(nil)
            return
        }
        move.stop()  // a part is moved among the others
        isolatedPart = part
        isolated = layer ?? (report.parts + report.references).first { $0.name == part }?.layer
        allSizes = false
        engine?.focus((report.parts + report.references).filter(seen).map(\.name))
        if let label = isolated, let layer = report.layers.first(where: { $0.label == label }), let file = layer.file {
            revealCode(file, find: layer.find)
        }
    }

    func keepIsolated(parts: [String: String], labels: [String: String]) {
        isolatedPart = isolatedPart.map { parts[$0] ?? $0 }
        isolated = isolated.map { labels[$0] ?? $0 }
    }

    // where each part goes when exploded, or moved in the code that isn't built yet
    var offsets: [String: SIMD3<Float>] {
        var out = moves
        guard explode > 0 else { return out }
        for (part, by) in goes { out[part, default: .zero] += SIMD3<Float>(by * explode) }
        return out
    }

    // where each part goes when they are shown apart: as code2cad.json says, or worked out when it says nothing of any part
    private var goes: [String: SIMD3<Double>] {
        guard let engine, let report = engine.report else { return [:] }
        if let apart, apart.id == report.id { return apart.by }
        let parts = (report.parts + report.references).filter { engine.meshes[$0.name] != nil }
        let said = parts.map { part in part.explode.flatMap { $0.count == 3 ? SIMD3($0[0], $0[1], $0[2]) : nil } ?? .zero }
        let by = Dictionary(zip(parts.map(\.name), said.contains { $0 != .zero } ? said : LiftOrder.apart(parts.map { engine.meshes[$0.name]!.positions })), uniquingKeysWith: { a, _ in a })
        apart = (report.id, by)
        return by
    }

    // the keys that aren't a tool's: E, and ⌫ for the selected part, as in the browser. True when it was for this
    func pressed(_ event: NSEvent) -> Bool {
        let typing = event.window?.firstResponder is NSText || naming != nil || flat.isOpen || ask.suggested != nil || tests.bent != nil
        let plain = event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        if exploder.pressed(event, free: !typing && plain && !event.modifierFlags.contains(.shift)) { return true }
        guard event.type == .keyDown, [51, 117].contains(event.keyCode), plain, !typing, !event.isARepeat, let selected, !tools.contains(where: \.isOn) else { return false }
        isolated == nil ? delete(selected) : say("Show all parts first, then delete it", good: false)
        return true
    }

    // of those, how far parts were moved since they were built
    var moves: [String: SIMD3<Float>] {
        guard let report = engine?.report else { return [:] }
        var out: [String: SIMD3<Float>] = [:]
        for (parts, by) in shifts.filter({ $0.on?.contains(report.id) ?? true }).map({ ($0.parts, $0.by) }) + [move.shift].compactMap({ $0 }) {
            for part in parts { out[part, default: .zero] += SIMD3<Float>(by) }
        }
        return out
    }

    // how see-through each part is: its layer's, or the Opacity slider's when more
    var clearness: [String: Double] {
        guard let report = engine?.report else { return [:] }
        var out: [String: Double] = [:]
        for part in report.parts + report.references {
            let clear = max(layerClear[part.layer] ?? 0, seeThrough)
            if clear > 0 { out[part.name] = clear }
        }
        return out
    }

    // the colour in the code that paints a layer, if it has one
    func colorMark(ofLayer label: String) -> ColorMark? {
        guard let key = colors.layers[label] else { return nil }
        return engine?.state?.colors?.first { $0.key == key }
    }

    // a colour picked for a layer, written into the code a moment after the picker stops
    private var recoloring: Task<Void, Never>?

    func recolor(layer label: String, _ color: Color) {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return }
        let hex = String(format: "#%02x%02x%02x", Int((rgb.redComponent * 255).rounded()), Int((rgb.greenComponent * 255).rounded()), Int((rgb.blueComponent * 255).rounded()))
        recoloring?.cancel()
        recoloring = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            inOrder { [self] in
                guard let mark = colorMark(ofLayer: label), mark.value.lowercased() != hex else { return }
                if drafts[mark.file] != nil { return notice = "Save or revert what you typed in \(mark.file) first" }
                let edit = NumberEdit(file: mark.file, line: mark.line, column: mark.column, old: mark.value, new: hex)
                if await write([edit]) { refreshShared() } else { notice = "The colour could not be written into the code: it changed meanwhile" }
            }
        }
    }

    // box: what to see, all of the model without one. up: on the screen, for a view straight from above or below
    struct Sight { let token: Int, direction: [Double]; var up: SIMD3<Double>?, box: PartStops.Box? }

    func lookFrom(_ direction: [Double], up: SIMD3<Double>? = nil, at box: PartStops.Box? = nil) {
        tokens += 1
        look = Sight(token: tokens, direction: direction, up: up, box: box)
    }

    // MARK: - code

    // a file of the model in the editor, at a line or at some text in it
    // quiet: only scrolled to, the keys stay where they are. opening: also when the code is hidden, for what asks for it. Else
    // it's there once the code is shown again, as in the browser
    func revealCode(_ name: String, line: Int? = nil, find: String? = nil, quiet: Bool = false, opening: Bool = false) {
        guard engine?.files.contains(where: { $0.name == name }) == true else { return }
        if opening { showCode = true }
        otherFile = nil
        ask.closeFile()
        file = name
        tokens += 1
        reveal = (tokens, name, line, find, quiet)
    }

    // a part's code: its layer's struct, as the browser shows it when a part is clicked
    func revealCode(of part: String, opening: Bool = false) {
        guard let report = engine?.report, let layerName = (report.parts + report.references).first(where: { $0.name == part })?.layer,
              let layer = report.layers.first(where: { $0.label == layerName }), let file = layer.file else { return }
        revealCode(file, find: layer.find, opening: opening)
    }

    // a size's number in the code
    func revealCode(ofSize key: String) {
        guard let place = places[key] else { return }
        revealCode(place.file, line: place.line)
    }

    // the package's folders and files, again when a file changes
    func loadFolders() {
        guard let engine else { return }
        Task { folders = await engine.folders() }
    }

    // a file from the tree: the model's own in the editor, another model's by switching to it, any other read-only
    func openFromTree(_ path: String, in folder: Folder) {
        let url = URL(fileURLWithPath: path)
        let name = url.lastPathComponent
        if url.deletingLastPathComponent().standardizedFileURL.path == sources?.standardizedFileURL.path, engine?.files.contains(where: { $0.name == name }) == true {
            return revealCode(name, opening: true)
        }
        if folder.model, folder.path != engine?.project.standardizedFileURL.path {
            guard !unsaved || confirmDiscard() else { return }
            return open(URL(fileURLWithPath: folder.path))
        }
        guard let engine else { return }
        Task {
            if let text = await engine.file(path) {
                showCode = true
                ask.closeFile()
                otherFile = (path, text)
            }
        }
    }

    func closeOtherFile() { otherFile = nil }

    func switchModel(_ folder: Folder) {
        guard folder.model, folder.path != engine?.project.standardizedFileURL.path, !unsaved || confirmDiscard() else { return }
        open(URL(fileURLWithPath: folder.path))
    }

    private func confirmDiscard() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Open another model?"
        alert.informativeText = "The code you typed and didn't save will be lost."
        alert.addButton(withTitle: "Open")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    // what fits at the caret: SourceKit-LSP's answer, as Xcode's, or the shared word list while it starts, can't, or has none
    func suggestions(_ file: String, _ text: String, _ caret: Int) async -> [Suggestion] {
        if let kit = sourceKit, let sources, !sourceKitFailed {
            let url = sources.appendingPathComponent(file)
            let answer: [SourceKit.Item]? = await withTaskGroup(of: [SourceKit.Item]?.self) { group in
                group.addTask {
                    guard await kit.start() else { return nil }
                    return await kit.complete(url, text, caret: caret)
                }
                group.addTask { try? await Task.sleep(nanoseconds: 1_500_000_000); return nil }  // the first answers wait for the package to be read
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
            if await kit.failed { sourceKitFailed = true }
            if let answer, !answer.isEmpty {
                return answer.enumerated().map { i, item in
                    Suggestion(id: i, label: item.label, insert: item.insert, detail: item.detail, kind: .init(lsp: item.kind),
                               from: item.from ?? Self.wordStart(text, caret), filter: item.filter, documentation: item.documentation)
                }
            }
        }
        let others = engine?.files.filter { $0.name != file }.map(\.text) ?? []
        guard let answer = Completion.suggest(text, caret: caret, texts: [text] + others, symbols: engine?.symbols ?? .init()) else { return [] }
        return answer.entries.enumerated().map { i, entry in
            Suggestion(id: i, label: entry.shown, insert: entry.insert, detail: entry.detail.isEmpty ? nil : entry.detail, kind: .init(shared: entry.kind),
                       from: answer.from, filter: entry.name, documentation: nil)
        }
    }

    // the names a file's code can use from letCAD and the model's other files, for its colours; kept while those don't change
    func colorNames(besides file: String) -> SwiftColors.Names {
        let library = engine?.libraryNames ?? .init()
        let others = (engine?.files ?? []).filter { $0.name != file }.map { drafts[$0.name]?.text ?? $0.text }
        if let last = lastColorNames, last.library == library, last.others == others { return last.names }
        let names = library.adding(SwiftColors.model(others))
        lastColorNames = (library, others, names)
        return names
    }
    private var lastColorNames: (library: SwiftColors.Names, others: [String], names: SwiftColors.Names)?

    private static func wordStart(_ text: String, _ caret: Int) -> Int {
        let units = Array(text.utf16.prefix(caret))
        var start = units.count
        while start > 0, let scalar = Unicode.Scalar(units[start - 1]), CharacterSet.alphanumerics.contains(scalar) || scalar == "_" { start -= 1 }
        return start
    }

    func text(_ name: String) -> String {
        drafts[name]?.text ?? engine?.files.first { $0.name == name }?.text ?? ""
    }

    func edit(_ name: String, _ text: String) {
        guard let saved = engine?.files.first(where: { $0.name == name })?.text else { return }
        let base = drafts[name]?.base ?? saved
        drafts[name] = text == base ? nil : Draft(base: base, text: text)
        steps.typed()
        sketchNow(typed: true)
    }

    var unsaved: Bool { !drafts.isEmpty }

    // ⌘S: every file typed in; the server compiles the code and rebuilds, as when it's saved from another editor
    func save() {
        Task { if let problem = await saveTyped() { notice = problem } }
    }

    // gives what is wrong, or nothing
    private func saveTyped() async -> String? {
        guard let engine, unsaved else { return nil }
        asked = nil  // the code may change the sizes: show what it builds
        defer { loadFolders() }  // git sees it changed
        for (name, draft) in drafts {
            guard await engine.save(name, old: draft.base, new: draft.text) else {
                return "\(name) changed on disk since you started typing. Copy your change, then reopen the file."
            }
            if drafts[name]?.text == draft.text { drafts[name] = nil }
        }
        if !unsaved { typedShown = false }  // the build that is coming has them
        return nil
    }

    // what is typed or slid goes into the files, before the parts change
    func saveAll() async -> String? {
        if let problem = await saveTyped() { return problem }
        writing?.cancel()
        refreshShared()
        await writeSizes()
        return nil
    }

    func revert() {
        if let file { drafts[file] = nil }
        steps.typed()
        sketchNow(typed: true)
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

    // every part as 3MF, STL and STEP, with the checks: `c2c build` into a folder you choose, then shown in Finder
    func exportAll() {
        guard let model = engine?.project, let command = Paths.command, !exporting else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        panel.message = "Choose a folder for the 3MF, STL and STEP files"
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
                    self.notice = "Export: " + (output.split(separator: "\n").last { $0.contains("PROBLEMS") || $0.contains("FAILED") || $0.contains("error") }.map(String.init) ?? "letcad build failed")
                }
            }
        }
    }

    nonisolated private static func run(_ command: URL, _ arguments: [String]) -> (Int32, String) {
        let process = Process()
        process.executableURL = command
        process.arguments = arguments
        process.environment = Paths.environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        guard (try? process.run()) != nil else { return (1, "could not start letcad") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    // one part, from the exact model the viewer shows
    func export(_ part: Report.Part, as kind: String) {
        guard let engine, let base = engine.state?.base, let url = engine.url, engine.report?.draft == false else { return }
        // stl/x.stl is step/x.step and 3mf/x.3mf
        let file = "\(kind)/" + String(part.file.dropFirst("stl/".count).dropLast(".stl".count)) + ".\(kind)"
        save(url.appendingPathComponent(base + file), as: "\(part.name).\(kind)", kind.uppercased())
    }

    // the whole model in one file, as the browser's Export
    enum Whole: String, CaseIterable {
        case print = "plate.3mf", cad = "assembly.step", stl = "plate.stl"
        var name: String { self == .print ? "3MF" : self == .cad ? "STEP" : "STL" }
        var use: String { self == .print ? "for printing" : self == .cad ? "for CAD" : "" }
    }

    // why there is no exact model of everything to export now
    var exportBlocked: String? {
        guard let engine, let report = engine.report else { return "Ready when the exact model is built" }
        let building = engine.state?.building
        if !report.draft, report.focus == nil, building != "code", building != "draft" { return nil }
        return building != nil ? "Ready when the exact model is built" : report.focus != nil ? "Show all parts first" : "Press Rebuild first, this is only a draft"
    }
    func canExport(_ kind: Whole) -> Bool { exportBlocked == nil && (kind == .cad || engine?.report?.parts.isEmpty == false) }

    func export(_ kind: Whole) {
        guard canExport(kind), let engine, let base = engine.state?.base, let url = engine.url, let report = engine.report else { return }
        let title = (report.title.isEmpty ? name : report.title).replacingOccurrences(of: "[/\\\\:]", with: "-", options: .regularExpression)
        save(url.appendingPathComponent(base + kind.rawValue), as: title + "." + kind.rawValue.split(separator: ".")[1], kind.name)
    }

    // fetched first, so that what is saved is the model that was shown
    private func save(_ file: URL, as name: String, _ kind: String) {
        Task {
            guard let (data, response) = try? await URLSession.shared.data(from: file) else { notice = "Can't export, the builder isn't running"; return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { notice = "The \(kind) file isn't made yet, try again in a moment"; return }
            guard let target = askTarget(name) else { return }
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
    let tree: PreviewTree
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}
