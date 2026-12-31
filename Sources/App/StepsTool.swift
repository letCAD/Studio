import StudioCore
import SwiftUI

// The steps of a part's code, folded out under it in the list of parts, and the part as it was after one of them, without some, or
// with one elsewhere. The code stays as it is until that is kept. The server reads the steps and makes the shapes, as for the
// browser page, and StudioCore's StepsShown says what is shown
@MainActor
final class StepsTool: ObservableObject {
    typealias Path = [Int]  // of a step in the open part: its place, then the one of a step inside it

    struct State {
        var busy = false, slow = false, writing = false
        var flat = false, needed = false, same = false
        var impossible = false  // the step can't go there
        var problem: StepsShown.Problem?
        var unkept: String?  // why it isn't written
        var broken: String?  // what a step added here broke after it
    }

    // where the server finds a part that isn't shown whole
    struct At: Encodable {
        let owner: String
        let step: Int
        var off: [Int]?
        var move: StepMove.Asked?
    }

    struct Row: Identifiable {
        let id: Path
        let step: CodeSteps.Step
    }

    @Published private(set) var parts: [CodeSteps.Part] = []
    @Published private(set) var open: String?  // the label of the part whose steps are listed
    @Published private(set) var shown: StepsShown?
    @Published private(set) var state = State()
    @Published private(set) var meshes: [String: Mesh] = [:]  // shown in place of the model's
    private(set) var drawn = 0 { didSet { workspace?.tools.forEach { $0.modelChanged() } } }  // goes up when they change
    @Published private(set) var chosen: Path?
    @Published var pointed: Path?
    @Published private var unfolded: Set<Path> = []

    private weak var workspace: Workspace?
    private var base: String?  // the build the meshes are of
    private var known: [String]?, back: Int?  // while a step is moved: what was wrong before, and the step shown before
    private var code = ""  // without its numbers, as it was
    private var expected: (step: Int, leaving: Bool, checks: Bool)?  // to show once the code is read again, when it is changed here
    private var leaving = false  // the whole part, once it is built with that
    private var checks = false, before: [String] = []  // the whole part is to be made with what was added, and what was wrong with it already
    private var turn = 0, asking = false, again = false
    private var reading: Task<Void, Never>?, built: String?

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    // MARK: - the list

    var part: CodeSteps.Part? { parts.first { $0.label == open } }
    func has(_ label: String) -> Bool { parts.contains { $0.label == label } }

    // of the open part, in the order shown
    var rows: [Row] {
        guard let part else { return [] }
        func inside(_ steps: [CodeSteps.Step], _ path: Path, _ order: [Int]) -> [Row] {
            order.flatMap { n in
                let id = path + [n]
                return [Row(id: id, step: steps[n])] + (unfolded.contains(id) ? inside(steps[n].steps, id, Array(steps[n].steps.indices)) : [])
            }
        }
        return inside(part.steps, [], here?.order ?? Array(part.steps.indices))
    }

    // what is shown, when it is of the open part
    var here: StepsShown? { shown.flatMap { $0.part.label == open ? $0 : nil } }
    var off: [Int] { here?.off ?? part?.off ?? [] }
    func isUnfolded(_ path: Path) -> Bool { unfolded.contains(path) }
    func fold(_ path: Path) { unfolded.formSymmetricDifference([path]) }

    func toggle(_ label: String) {
        (open, chosen, pointed, unfolded) = (open == label ? nil : label, nil, nil, [])
        ahead()
    }

    // a part was selected: its steps take the place of another's, but don't open by themselves
    func select(_ label: String) { if open != nil, open != label, has(label) { toggle(label) } }

    // the line that made the surface clicked on the model
    func show(_ file: String, line: Int, in label: String) {
        guard let workspace, has(label) else { return }
        if open != label { toggle(label) }
        let text = workspace.text(file)
        func lines(_ s: CodeSteps.Step) -> Int { text.slice(utf16: s.from, s.to).count { $0.isNewline } + 1 }
        chosen = smallest { $0.file == file && $0.line == line } ?? smallest { $0.file == file && $0.line <= line && line < $0.line + lines($0) }
        if let chosen { for n in 1..<max(chosen.count, 1) { unfolded.insert(Array(chosen.prefix(n))) } }
    }

    // the step the caret is in
    func at(_ caret: Int, in file: String?) -> Path? { caret == 0 ? nil : smallest { $0.file == file && $0.from <= caret && caret <= $0.to } }

    private func smallest(_ fits: (CodeSteps.Step) -> Bool) -> Path? {
        func all(_ steps: [CodeSteps.Step], _ path: Path) -> [Row] { steps.indices.flatMap { [Row(id: path + [$0], step: steps[$0])] + all(steps[$0].steps, path + [$0]) } }
        return all(part?.steps ?? [], []).filter { fits($0.step) }.min { $0.step.to - $0.step.from < $1.step.to - $1.step.from }?.id
    }

    // the flat step at that place, as the code has it now
    func sketched(_ place: StepSketch.Place) -> CodeSteps.Step? {
        func find(_ steps: [CodeSteps.Step]) -> CodeSteps.Step? { steps.lazy.compactMap { $0.sketch == place ? $0 : find($0.steps) }.first }
        return parts.lazy.compactMap { find($0.steps) }.first
    }

    // the code to mark in that file
    func marked(in file: String?) -> NSRange? {
        guard let path = pointed ?? chosen, let first = path.first, let part, part.steps.indices.contains(first) else { return nil }
        var step = part.steps[first]
        for n in path.dropFirst() { guard step.steps.indices.contains(n) else { return nil }; step = step.steps[n] }
        return step.file == file ? NSRange(location: step.from, length: step.to - step.from) : nil
    }

    // MARK: - what a click asks for

    func click(_ row: Row) {
        chosen = row.id
        guard let workspace, let part else { return }
        if workspace.showCode { workspace.revealCode(row.step.file, line: row.step.line - 1, quiet: true) }
        if row.step.sketch != nil { return workspace.flat.open(row.step) }
        workspace.flat.close()
        // the last one is the part as it is
        if part.back, row.id.count == 1, !workspace.unsaved { show(part, row.id[0], off) }
    }

    // its eye: the part without that step, or with it again
    func turn(_ n: Int) {
        guard let part, part.back, workspace?.savedForNames() == true else { return }
        show(part, here?.step ?? part.steps.count - 1, off.contains(n) ? off.filter { $0 != n } : (off + [n]).sorted())
    }

    func canMove(_ n: Int) -> Bool { here?.move.map { $0.from == n } ?? true }

    // the part with that step elsewhere, before the code changes. to: its place in the new order
    func tryMove(_ n: Int, to: Int) {
        guard let part, part.back, canMove(n), workspace?.savedForNames() == true else { return }
        if here?.isTurned == true { return showAllFirst() }
        guard n != to else { if here?.move != nil { cancelMove() }; return }
        let known = here?.move == nil ? nil : known, back = here.flatMap { $0.move == nil ? $0.step : self.back }
        chosen = [n]
        show(part, part.steps.count - 1, part.off, move: .init(from: n, to: to))
        (self.known, self.back) = (known, back)
    }

    private func showAllFirst() { workspace?.say("Show all steps, or keep them in the code, before you move or remove one", good: false) }

    func cancelMove() {
        guard let shown else { return }
        if let back { return show(shown.part, back, shown.part.off) }
        now()
        ahead()  // its program has the other order
    }

    func showAll() { if let shown { show(shown.part, shown.step, shown.part.off) } }

    // Escape
    func leave() { shown?.move == nil ? now() : cancelMove() }

    private func show(_ part: CodeSteps.Part, _ step: Int, _ off: [Int], move: StepsShown.Move? = nil) {
        guard move != nil || step < part.steps.count - 1 || off != part.off else { return now() }
        workspace?.flat.close()
        if shown?.part.owner != part.owner { forget() }
        (known, back, leaving, checks) = (nil, nil, false, false)
        (shown, code) = (StepsShown(part, step: step, off: off, move: move), codeNow)
        workspace?.stepping()
        state = State(flat: state.flat)
        turn += 1
        ask()
    }

    // the whole part again
    func now() {
        guard shown != nil else { return }
        shown = nil
        forget()
    }

    func reset() {
        now()
        (parts, open, chosen, pointed, unfolded, built) = ([], nil, nil, nil, [], nil)
    }

    private func forget() {
        turn += 1
        if !meshes.isEmpty { (meshes, drawn) = ([:], drawn + 1) }
        (base, expected, leaving, checks, known, back, state) = (nil, nil, false, false, nil, nil, State())
    }

    // for what is asked of a part in the model; nil when it is whole
    func at(_ part: String) -> At? {
        guard let shown, meshes[part] != nil else { return nil }
        return At(owner: shown.part.owner, step: shown.step, off: shown.off)
    }

    // MARK: - its shape

    // the server makes one at a time: the latest sizes and step next
    func ask() {
        guard shown != nil else { return }
        state.busy = true
        guard !asking else { return again = true }
        asking = true
        let late = Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if !Task.isCancelled { state.slow = true }
        }
        Task {
            repeat {
                again = false
                await load()
                if checks, !again, shown != nil { await checkWhole() }
            } while again && shown != nil
            late.cancel()
            asking = false
            (state.busy, state.slow) = (false, false)
        }
    }

    private func answer(_ shown: StepsShown, _ step: Int, asWritten: Bool = false) async -> Engine.Answer<Engine.StepAnswer> {
        guard let workspace, let engine = workspace.engine else { return .problem("The builder isn't running") }
        let owner = shown.part.owner, move = asWritten ? nil : shown.move.map { StepMove.Asked(owner: owner, from: $0.from, to: $0.to, names: shown.part.steps.map(\.name)) }
        return await engine.steps(At(owner: owner, step: step, off: asWritten || move != nil ? nil : shown.off, move: move), workspace.values)
    }

    // what was added may be fine there, and break a step after it
    private func checkWhole() async {
        let mine = turn, now = await wholeProblems()
        guard mine == turn, !again, let now else { return }
        checks = false
        state.broken = now.first { !before.contains($0) }
    }

    // of the part as its code makes it; nil when it was stopped
    private func wholeProblems() async -> [String]? {
        guard let shown else { return nil }
        switch await answer(shown, shown.part.steps.count - 1, asWritten: true) {
        case .done(let whole): return whole.problems
        case .problem("stopped"): return nil
        case .problem(let text): return [text]
        }
    }

    private func load() async {
        guard let shown, let url = workspace?.engine?.url else { return }
        let mine = turn
        if shown.move != nil, known == nil {
            let before = await wholeProblems()
            guard mine == turn else { return }
            known = before ?? []
        }
        let answer = await answer(shown, shown.step)
        guard mine == turn else { return }
        // the first step that says so is the one that broke it
        func broke(_ problems: [String], failed: Bool) async {
            let found = await shown.broke(problems, failed: failed) { step, asWritten in
                guard mine == self.turn else { return nil }
                switch await self.answer(shown, step, asWritten: asWritten) {
                case .done(let said): return .init(problems: said.problems, error: nil)
                case .problem(let text): return .init(problems: [], error: text)
                }
            }
            if mine == turn { state.problem = found }
        }
        switch answer {
        case .problem("stopped"): break
        case .problem(let text):
            (state.flat, state.needed, state.same, state.impossible) = (false, false, false, shown.move != nil)
            await broke([text], failed: true)
        case .done(let made):
            if made.base != base {
                var loaded: [String: Mesh] = [:]
                for part in made.parts {
                    guard let mesh = await Mesh.load(url.appendingPathComponent(made.base + part.file), edges: part.edges.map { url.appendingPathComponent(made.base + $0) }, lined: true) else { return }
                    loaded[part.name] = mesh
                }
                guard mine == turn else { return }
                (meshes, base, drawn) = (loaded, made.base, drawn + 1)
            }
            let whole = workspace?.engine?.meshes ?? [:]
            (state.flat, state.needed, state.impossible) = (made.flat, made.needed, false)
            state.same = shown.move != nil && meshes.allSatisfy { name, mesh in whole[name].map { StepsShown.isSame($0.positions, mesh.positions) } ?? false }
            let problems = made.problems.filter { shown.move == nil || known?.contains($0) != true }  // only what the move did
            if problems.isEmpty { state.problem = nil } else { await broke(problems, failed: false) }
        }
    }

    // compiled before the first click
    private func ahead() {
        guard shown == nil, part?.back == true, let workspace, let engine = workspace.engine else { return }
        Task { _ = await engine.steps(nil, workspace.values) }
    }

    // MARK: - what happens to the model and its code meanwhile

    private var codeNow: String { StepsShown.withoutNumbers((workspace?.engine?.files ?? []).map { "\($0.name)\n\($0.text)" }.joined(separator: "\n")) }

    func modelChanged() {
        guard let engine = workspace?.engine, let report = engine.report, report.id != built else { return }
        built = report.id
        read()
        guard shown != nil else { return ahead() }
        let names = (report.parts + report.references).map(\.name)
        if (leaving && engine.state?.current != false) || (!meshes.isEmpty && !names.contains { meshes[$0] != nil }) { return now() }
        ask()
    }

    func codeChanged() {
        if shown != nil, codeNow != code {
            if let expected {
                turn += 1
                chosen = nil
                shown?.step = expected.step
                shown?.move = nil
                (leaving, checks, code) = (expected.leaving, expected.checks, codeNow)
                (self.expected, known, back, state) = (nil, nil, nil, State(flat: state.flat))
            } else {
                now()
            }
        }
        read()
    }

    // the shape shown wouldn't follow what is typed
    func typed() {
        now()
        (chosen, pointed) = (nil, nil)
        read(after: 150)
    }

    private func read(after ms: UInt64 = 0) {
        reading?.cancel()
        reading = Task {
            struct Asked: Encodable { let typed: [String: String] }
            if ms > 0 { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
            guard !Task.isCancelled, let workspace, let engine = workspace.engine else { return }
            let answer: Engine.Answer<[CodeSteps.Part]> = await engine.ask("/steps", Asked(typed: workspace.drafts.mapValues(\.text)))
            guard !Task.isCancelled, case .done(let now) = answer, now != parts else { return }
            parts = now
            if let open, !has(open) { self.open = nil }
            guard let shown else { return ahead() }
            guard let part = now.first(where: { $0.owner == shown.part.owner }), part.back else { return self.now() }
            if !shown.isTurned { self.shown?.off = part.off }
            self.shown?.part = part
            turn += 1
            ask()  // they may be others now
        }
    }

    // MARK: - the shape tools, which write after the step shown

    struct Wrote { let owner: String; let step: Int }

    // whole: for one that needs the part as it is now
    func allows(whole: Bool = false) -> Bool { shown.map { !whole && !$0.isTurned && $0.move == nil } ?? true }

    func place(in owner: String) -> StepEdit.Place? {
        guard let shown, shown.part.owner == owner, shown.part.steps.indices.contains(shown.step) else { return nil }
        return .init(step: shown.step, name: shown.part.steps[shown.step].name)
    }

    func onlySketch(_ owner: String) -> String? {
        shown?.part.owner == owner && state.flat ? "There is only a sketch at this step, go on to the one that makes it a solid" : nil
    }

    // a call is about to be written there: it is shown next, and whether the part can still be made to its end
    func writing(in owner: String) async -> Wrote? {
        guard let place = place(in: owner) else { return nil }
        before = await wholeProblems() ?? []
        expected = (place.step + 1, false, true)
        return Wrote(owner: owner, step: place.step + 1)
    }
    func wroteNothing() { expected = nil }

    // ⌘Z takes it out and shows the step before it, ⇧⌘Z brings it back
    func stepping(_ wrote: Wrote, back: Bool) {
        guard let shown, shown.part.owner == wrote.owner, allows() else { return }
        let step = !back ? wrote.step : shown.step >= wrote.step ? shown.step - 1 : shown.step
        expected = (step, back && step >= shown.part.steps.count - 2, !back)
    }

    // MARK: - in the code

    private struct Off: Encodable { let owner: String; let off: [Int]; let names: [String] }
    private struct Gone: Encodable { let owner: String; let step: Int; let names: [String] }

    // the steps that are off become comments, and those turned on again code
    func keep() {
        guard let shown, shown.isTurned else { return }
        write(Off(owner: shown.part.owner, off: shown.off, names: shown.part.steps.map(\.name)), to: "/steps/off", then: (shown.step, shown.atEnd), "Not kept")
    }

    func applyMove() {
        guard let shown, let move = shown.move, !state.impossible else { return }
        write(StepMove.Asked(owner: shown.part.owner, from: move.from, to: move.to, names: shown.part.steps.map(\.name)), to: "/steps/move", then: (shown.step, true), "Not moved")
    }

    private func write(_ asked: some Encodable, to path: String, then: (step: Int, leaving: Bool), _ not: String) {
        guard let workspace, !state.writing else { return }
        let owner = shown?.part.owner
        state.writing = true
        Task {
            expected = (then.step, then.leaving, false)
            let problem = await workspace.write(asked, to: path)
            guard shown?.part.owner == owner else { return }
            state.writing = false
            if let problem { (expected, state.unkept) = (nil, "\(not): \(problem)") }
        }
    }

    func remove(_ n: Int) {
        guard let workspace, let part, part.steps.indices.contains(n) else { return }
        if here?.isTurned == true { return showAllFirst() }
        if here?.move != nil { now() }
        let step = part.steps[n]
        Task {
            if let here {
                let now = here.step >= n ? here.step - 1 : here.step
                expected = (now, now >= part.steps.count - 2, false)
            }
            let problem = await workspace.write(Gone(owner: part.owner, step: n, names: part.steps.map(\.name)), to: "/steps/remove")
            if problem != nil { expected = nil }
            workspace.say(problem.map { "\(step.title) isn't removed: \($0)" } ?? "Removed \(step.title). ⌘Z brings it back", good: problem == nil)
        }
    }
}
