import AppKit
import StudioCore
import SwiftUI

// Tests of how far a part bends when it is pressed or pinched, as the browser's test.js. A test is set up here by clicking the model
// and kept in the project's simulation.json; the server has Gmsh and CalculiX solve it. StudioCore's SimulationPage has the words
@MainActor
final class TestTool: ObservableObject, ModelTool {
    enum Load { case pinch, spot, face }
    struct Pick { let say, part: String; let take: (Hit, SimulationPlace) -> Void }  // waiting for a click
    // what a result was asked for, to tell when it is old
    struct Asked: Equatable { let test: SimulationTest; let materials: [String: SimulationMaterial]; let model: String }
    struct Outcome { let n: Int; var result: SimulationResult; let asked: Asked; let before: SimulationResult? }
    struct Run { let id: String; let asked: Asked; let before: SimulationResult?; var file: String?; var step = "Starting"; var answers = 0; var isKept = false }
    // share: of the bend, 0 to 1; times: how much larger than real
    struct Drawing: Equatable { enum By { case moves, stress }; let id: String; var by = By.moves; var share = 1.0; var times = 1.0 }
    // the bent part, in place of the model
    struct Bent: Equatable {
        let n: Int, drawing: Drawing, result: SimulationResult
        let clear: String?  // drawn beside it, as it must not be reached
        var top: Double { drawing.by == .moves ? result.most?.value ?? 0 : result.worst?.value ?? 1 }  // pressed spots go past the scale's end
        static func == (a: Self, b: Self) -> Bool { (a.n, a.drawing, a.clear) == (b.n, b.drawing, b.clear) }
    }
    struct Mark: Equatable { let at, normal: SIMD3<Double>; let radius: Double?; let push: SIMD3<Double>? }  // push: which way it is pressed, nil where it is held

    @Published private(set) var page: SimulationPage?
    @Published private(set) var open: String?  // the test being looked at
    @Published private(set) var isEditing = false  // its settings are shown, not only its row
    @Published var options = false  // and the ones that are rarely changed
    @Published private(set) var pick: Pick?
    @Published private(set) var note = ""
    @Published private(set) var problem: String?
    @Published private(set) var running: Run?
    @Published private(set) var queue: [String] = []
    @Published private(set) var wanted: [String]?  // asked for while Gmsh or CalculiX is missing, run once they are installed
    @Published private(set) var isSlow = false  // installing takes long enough to say what may hold it up
    @Published private(set) var outcomes: [String: Outcome] = [:]
    @Published var drawing: Drawing?
    @Published var isShown = false { didSet { if !isShown { stop(); hideResult() } } }  // the left panel shows the tests

    private weak var workspace: Workspace?
    private(set) var shown: String?
    private var saved = SimulationFile()  // as the server has it
    private var saving: Task<Void, Never>?, loading = false, results = 0
    private var chosen: [String: PartMaterial] = [:]  // just written in the code, until the model is built with it

    func follow(_ workspace: Workspace) { self.workspace = workspace }
    private var engine: Engine? { workspace?.engine }

    var tests: [SimulationTest] { page?.file.tests ?? [] }
    var test: SimulationTest? { tests.first { $0.id == open } }
    var parts: [String] { engine?.report.map { ($0.parts + $0.references).map(\.name) } ?? [] }
    var isExact: Bool { engine?.state?.testable == true }
    var canRun: Bool { isExact && running == nil && page?.installing == nil }

    // another model was opened: nothing of this one is kept
    func reset() {
        stop()
        (page, open, isEditing, options, problem, running, queue, wanted, outcomes, drawing, chosen) = (nil, nil, false, false, nil, nil, [], nil, [:], nil, [:])
    }

    // MARK: - simulation.json

    private func load() async {
        guard !loading, let engine else { return }
        loading = true
        defer { loading = false }
        guard let now = await engine.testPage(), engine === self.engine else { return }  // nil from an older one
        (page, saved) = (now, now.file)
    }

    func change(_ id: String? = nil, _ change: (inout SimulationTest) -> Void) {
        guard let at = page?.file.tests.firstIndex(where: { $0.id == id ?? open }) else { return }
        change(&page!.file.tests[at])
        save()
    }

    private func save() {
        let before = saving
        saving = Task {
            await before?.value
            guard let engine, let next = page?.file, next != saved else { return }
            let wrong = await engine.save(next, over: saved)
            if wrong == nil { saved = next; return }
            problem = wrong
            await load()
        }
    }

    func allSaved() async { await saving?.value }

    // parts have other names, and simulation.json with them
    func renamed(_ parts: [String: String]) {
        chosen = Dictionary(chosen.map { (parts[$0] ?? $0, $1) }, uniquingKeysWith: { a, _ in a })
        if page != nil { Task { await load() } }
    }

    // MARK: - what parts are made of: in their code, or in simulation.json where the code has no place for it

    func material(of part: String) -> PartMaterial? {
        chosen[part] ?? engine?.report.flatMap { ($0.parts + $0.references).first { $0.name == part }?.material }
            ?? page?.file.materials[part].map { PartMaterial(name: $0.name, stiffness: $0.stiffness, strength: $0.strength, poisson: $0.poisson, code: "") }
    }

    func make(_ part: String, of wanted: PartMaterial) {
        guard let page, let workspace else { return }
        let ready = page.presets.contains(wanted), own = SimulationMaterial(wanted.name, stiffness: wanted.stiffness, strength: wanted.strength, poisson: wanted.poisson)
        Task {
            problem = await workspace.change { engine in
                switch await engine.make(part, preset: ready ? wanted.code : nil, custom: ready ? nil : own) {
                case .wrote(let edit):
                    self.chosen[part] = wanted
                    workspace.remember(edit)
                    if self.page?.file.materials.removeValue(forKey: part) != nil { self.save() }
                    if !ready { workspace.revealCode(edit.file, line: edit.at) }
                case .noPlace:
                    self.page?.file.materials[part] = own
                    self.save()
                case .problem(let text): return text
                }
                return nil
            }
            if let problem, !isShown { workspace.say(problem, good: false) }
        }
    }

    // figures of one's own start from the ones it has
    func makeOwn(_ part: String) {
        let now = material(of: part)
        make(part, of: PartMaterial(name: "Custom", stiffness: now?.stiffness ?? 2000, strength: now?.strength, poisson: now?.poisson ?? 0.35, code: ""))
    }

    func undone() { chosen = [:] }

    // for a part's menu
    func actions(for part: String) -> [PartAction] {
        guard let page else { return [] }
        let now = material(of: part)
        return [
            PartAction(title: now.map { "Made of \($0.name == "Custom" ? "\(SimulationWords.digits($0.stiffness)) MPa" : $0.name)" } ?? "Made of", icon: WebIcon.material,
                       inside: page.presets.map { preset in PartAction(title: preset.name) { self.make(part, of: preset) } } + [PartAction(title: "Other…") { self.makeOwn(part) }]),
            PartAction(title: "Test How Far It Bends", icon: WebIcon.flask) { self.add(part) },
            .divider(3),
        ]
    }

    // MARK: - changing a test

    private var newId: String { "test-" + String(Int(Date().timeIntervalSince1970 * 1000), radix: 36) }

    func add(_ part: String? = nil) {
        guard page != nil, let part = part ?? engine?.report?.parts.first?.name ?? parts.first else { return }
        UserDefaults.standard.set("tests", forKey: "code2cad.side")
        stop()
        hideResult()
        open = page!.file.add(part, id: newId)
        (isEditing, options, problem) = (true, false, nil)
        save()
    }

    // a click unfolds the settings, another folds them; the result stays with the test
    func choose(_ id: String) {
        stop()
        problem = nil
        (isEditing, open, options) = (open != id || !isEditing, id, false)
        showResult(id)
    }

    func duplicate() {
        guard let open else { return }
        let id = newId
        page?.file.duplicate(open, as: id)
        self.open = id
        hideResult()
        save()
    }

    func delete() {
        stop()
        hideResult()
        page?.file.tests.removeAll { $0.id == open }
        if let open { outcomes[open] = nil }
        (open, isEditing) = (nil, false)
        save()
    }

    // MARK: - picking places on the model

    var isOn: Bool { pick != nil }
    func stop() { if pick != nil { pick = nil } }

    func pressed(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, !(event.window?.firstResponder is NSText) else { return false }
        if isOn { stop(); return true }
        if drawing != nil { hideResult(); return true }
        return false
    }

    func modelChanged() { shown = workspace?.modelId }

    private func ask(_ say: String, _ take: @escaping (Hit, SimulationPlace) -> Void) {
        guard let test, let workspace else { return }
        hideResult()
        workspace.steps.now()  // places are of the whole part
        (pick, note, problem) = (Pick(say: say, part: test.part, take: take), "\(say), Esc to stop", nil)
        workspace.took(self)
    }

    func click(_ hit: Hit?, adding: Bool, twice: Bool) {
        guard let hit, let pick, let mesh = engine?.meshes[hit.part], let box = mesh.box, mesh.normals.indices.contains(3 * hit.triangle) else { return }
        guard hit.part == pick.part else {
            note = "That is the \(partLabel(hit.part)). Click the \(partLabel(pick.part)): turn, cut or hide what is in front"
            return
        }
        stop()
        pick.take(hit, SimulationPlace(at: hit.point, facing: SIMD3(mesh.normals[3 * hit.triangle]), in: (SIMD3(box.low), SIMD3(box.high))))
    }

    func press(_ kind: Load) {
        let force = test?.presses.first?.force ?? 100
        ask(kind == .pinch ? "Click one side, the other is found for you" : kind == .spot ? "Click the spot to press" : "Click the face to press") { [self] hit, place in
            var place = place, press = SimulationPress(at: place, force: force)
            if kind != .face { place.radius = 3; press.at = place }
            if kind == .pinch {
                guard let other = engine?.meshes[hit.part].flatMap({ place.opposite($0.positions) }) else { return problem = "There is nothing on the other side of that point to press on" }
                press.opposite = other
            }
            change { $0.presses.append(press) }
            if kind != .pinch, test?.held.isEmpty == true { hold() }  // pressed from one side, it needs something to push against
        }
    }

    func hold() {
        ask(test?.held.isEmpty == true && test?.isBalanced == false ? "Now click a face that is held still" : "Click a face that is held still") { _, place in self.change { $0.held.append(place) } }
    }

    // a place that isn't found any more, clicked again
    func pickAgain(_ name: String) {
        ask("Click the place again") { [self] _, place in
            change { test in
                let radius = test[place: name]?.radius
                test[place: name] = place
                test[place: name]?.radius = radius
            }
            if let open { outcomes[open]?.result.unclear?.removeAll { $0 == name } }
        }
    }

    // MARK: - running

    // changes with the code and the sizes, unlike the report, which is another when only the checks are done
    private var model: String { "\(engine?.state?.code ?? 0) \(engine?.state?.report?.values.map(\.value) ?? [])" }
    private func asked(_ test: SimulationTest) -> Asked { Asked(test: test.asked, materials: page?.file.materials ?? [:], model: model) }
    func isOld(_ test: SimulationTest) -> Bool { outcomes[test.id].map { $0.asked != asked(test) } ?? false }
    func lacks(_ test: SimulationTest) -> String? { test.lacks(material: material(of: test.part) != nil) }

    func run(_ ids: [String]? = nil) {
        let ids = ids ?? tests.filter { lacks($0) == nil }.map(\.id)
        stop()
        problem = nil
        if let open, ids.contains(open) { isEditing = false }  // its row says how it goes
        Task {
            await allSaved()
            if page?.tools.ready != true { await load() }  // they may have been installed since
            guard page?.tools.ready == true else {
                page?.installFailure = nil
                return wanted = ids
            }
            (wanted, queue) = (nil, ids)
            await next()
        }
    }

    private func next() async {
        while running == nil, !queue.isEmpty {
            let id = queue.removeFirst()
            guard let engine, let test = tests.first(where: { $0.id == id }) else { continue }
            running = Run(id: id, asked: asked(test), before: outcomes[id].flatMap { $0.result.error == nil ? $0.result : nil })
            switch await engine.simulate(id) {
            case .problem(let text): (running, queue, problem) = (nil, [], text)
            case .done(let answer):
                running?.file = answer.result
                await follow(engine, answer.result)
            }
        }
    }

    // a first, rough answer, then closer ones, until the server has no test under way
    private func follow(_ engine: Engine, _ file: String) async {
        let start = Date()
        var seen = false
        await engine.reload()
        while engine === self.engine, let run = running, run.file == file {
            if let now = engine.state?.simulating, now.id == run.id {
                seen = true
                if now.step != run.step { running?.step = now.step }
                if now.answers > run.answers {
                    running?.answers = now.answers
                    if let result = await engine.result(file), running?.file == file { keep(result, isLast: false) }
                }
            } else if seen || Date().timeIntervalSince(start) > 1.5 {
                var last = SimulationResult()
                last.error = "It stopped without an answer"
                let result = await engine.result(file) ?? last
                guard engine === self.engine else { return }
                keep(result, isLast: true)
                running = nil
                return
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func keep(_ result: SimulationResult, isLast: Bool) {
        guard let run = running, let test = tests.first(where: { $0.id == run.id }), result.error != "Stopped" else { return }
        let wasClosed = run.isKept && drawing?.id != run.id  // since the first answer
        results += 1
        running?.isKept = true
        outcomes[run.id] = Outcome(n: results, result: result, asked: run.asked, before: run.before)
        if isLast, result.error == nil {
            var noted = test
            noted.note(result)
            if noted != test { change(run.id) { $0 = noted } }
        }
        guard isShown, pick == nil, !wasClosed, open == run.id || !isEditing else { return }
        // folded unless it was opened meanwhile, or something of it must be answered first
        if open != run.id { (open, isEditing, options) = (run.id, false, false) }
        if result.unclear?.isEmpty == false || result.bare?.isEmpty == false { isEditing = true }
        showResult(run.id)
    }

    // no closer answer: the one there is does
    func stopRun() {
        if running?.answers == 0 { queue = [] }
        Task { _ = await engine?.send([String: String](), to: "/simulate/stop") }
    }

    // MARK: - Gmsh and CalculiX, asked for only when a test is run without them

    func install() {
        guard let engine else { return }
        isSlow = false
        say("Starting")
        Task {
            if let problem = await engine.send([String: String](), to: "/simulation/install") { return say(nil, failure: problem) }
            let start = Date()
            await engine.reload()
            while engine === self.engine, let step = engine.state?.installing {
                if page?.installing != step { page?.installing = step }
                if !isSlow, Date().timeIntervalSince(start) > 45 { isSlow = true }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            await allSaved()
            await load()
            guard page?.tools.ready == true else { return }
            while wanted != nil, !isExact, engine === self.engine { try? await Task.sleep(nanoseconds: 300_000_000) }
            if let wanted, engine === self.engine { run(wanted) }
        }
    }

    func stopInstalling() {
        wanted = nil
        Task { _ = await engine?.send([String: String](), to: "/simulation/install/stop") }
    }

    func notNow() {
        wanted = nil
        say(nil)
    }

    private func say(_ step: String?, failure: String? = nil) {
        page?.installing = step
        page?.installFailure = failure
    }

    // MARK: - on the model

    func showResult(_ id: String) {
        guard let outcome = outcomes[id], outcome.result.error == nil else { return hideResult() }
        if drawing?.id != id { drawing = Drawing(id: id, by: drawing?.by ?? .moves) }  // as it really is at first: enlarged, it can seem to reach a part that it doesn't
        workspace?.lookAtOther()
    }

    func hideResult() { if drawing != nil { drawing = nil } }

    var bent: Bent? {
        guard let drawing, let outcome = outcomes[drawing.id], let test = tests.first(where: { $0.id == drawing.id }) else { return nil }
        return Bent(n: outcome.n, drawing: drawing, result: outcome.result, clear: outcome.result.supports.contains { $0.part == test.clear } ? nil : test.clear)
    }

    var marks: [Mark] {
        guard isShown, let test else { return [] }
        let box = engine?.meshes[test.part]?.box.map { (low: SIMD3<Double>($0.low), high: SIMD3<Double>($0.high)) }
        guard box != nil else { return [] }
        func normal(_ p: SimulationPlace) -> SIMD3<Double> { p.normal.count == 3 ? SIMD3(p.normal[0], p.normal[1], p.normal[2]) : SIMD3(0, 0, 1) }
        return test.held.map { Mark(at: $0.now(in: box), normal: normal($0), radius: $0.radius, push: nil) } + test.presses.flatMap { press -> [Mark] in
            let at = press.at.now(in: box)
            guard let other = press.opposite else {
                return [Mark(at: at, normal: normal(press.at), radius: press.at.radius, push: press.direction.map { SIMD3($0[0], $0[1], $0[2]) } ?? -normal(press.at))]
            }
            let far = other.now(in: box)
            return [Mark(at: at, normal: normal(press.at), radius: press.at.radius, push: far - at), Mark(at: far, normal: normal(other), radius: other.radius, push: at - far)]
        }
    }

    // a new model is on screen: results stay, marked as from before it
    func modelIsNew(_ isNew: Bool) {
        if isNew { chosen = [:] }
        if page == nil { Task { await load() } }
    }
}
