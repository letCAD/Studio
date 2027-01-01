import Foundation
import StudioCore
import SwiftUI

// The 2D sketches of the model flat in place of it, as in the browser: those drawn by rules, `Outline { … }`, and
// its other flat shapes from the Sketch button, and any flat step from the list of parts. StudioCore's FlatSketch says what is in one, and FlatSketchLayout where it is drawn
@MainActor
final class FlatTool: ObservableObject {
    typealias Edit = FlatSketchLayout.Edit
    private struct Source { var step: CodeSteps.Step; let place: StepSketch.Place, isRuled: Bool }

    @Published private(set) var isOpen = false
    @Published private(set) var isBeside = false  // the list of parts stays in sight, as a step in it was clicked
    @Published private(set) var sketches: [FlatSketch] = []
    @Published private(set) var chosen = 0
    @Published private(set) var ruled: [FlatSketch] = []  // those of the model that have rules
    @Published private(set) var late: String?  // why it isn't the newest
    @Published private(set) var read: OutlineAnswer.Read?  // what the code has for it
    @Published private(set) var picked: [Int] = []  // one or two, for a rule to add
    @Published private(set) var isAdding = false
    @Published private(set) var point: Int?  // the one of the code whose numbers are open
    @Published private(set) var typing: Edit?  // the size that is typed over the drawing
    @Published var lit = FlatSketchLayout.Lit()
    var window: FlatSketchLayout.Window?  // what is seen of it, kept while a size changes

    private weak var workspace: Workspace?
    private var source: Source?  // while the sketch of a step without rules is shown
    private var asking = false, again = false, tries = 0, readOf = "", unread: String?, refused: String?

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    var sketch: FlatSketch? { sketches.indices.contains(chosen) ? sketches[chosen] : nil }
    var sizes: [OutlineAnswer.Size?] { read.flatMap { r in sketch.map { $0.sizes(r) } } ?? [] }

    // MARK: - open and closed

    // the flat shapes of the code that no sketch with rules is of
    var shapes: [CodeSteps.Step] { (workspace?.steps.parts ?? []).shapes.filter { ruled($0) == nil } }
    var isThere: Bool { !ruled.isEmpty || !shapes.isEmpty }

    private func ruled(_ step: CodeSteps.Step) -> Int? {
        guard let workspace, !ruled.isEmpty, let rules = step.rules(in: workspace.text(step.file)) else { return nil }
        return ruled.firstIndex { $0.sides.contains { $0.file == step.file && rules.contains($0.line ?? 0) } }
    }

    func toggle() {
        if isOpen { return close() }
        if !ruled.isEmpty { open(ruled, 0, beside: false) } else if let first = shapes.first { open(first, beside: false) }
    }

    // MARK: - the menu of them

    enum Choice: Hashable { case ruled(Int), shown(Int), shape(String) }
    var choice: Choice { source == nil ? .ruled(chosen) : .shown(chosen) }
    var choices: [(id: Choice, label: String)] {
        let shown = source.map { s in
            sketches.isEmpty ? [(Choice.shown(0), s.step.label)] : sketches.indices.map { (Choice.shown($0), FlatSketch.label($0, of: sketches)) }
        } ?? [], shapes = shapes
        return (shapes.contains { $0.sketch == source?.place } ? [] : shown) + ruled.indices.map { (.ruled($0), FlatSketch.label($0, of: ruled)) }
            + shapes.flatMap { s in s.sketch == source?.place ? shown : [(.shape(StepSketch.asked(s.sketch!)), s.label)] }
    }
    func choose(_ choice: Choice) {
        switch choice {
        case .shown(let n): choose(n)
        case .ruled(let n): source = nil; open(ruled, n, beside: isBeside)
        case .shape(let id): if let step = shapes.first(where: { $0.sketch.map(StepSketch.asked) == id }) { open(step, beside: isBeside) }
        }
    }

    private func open(_ all: [FlatSketch], _ n: Int, beside: Bool) {
        guard let workspace else { return }
        workspace.tools.forEach { $0.stop() }
        workspace.ask.hide()
        workspace.tests.hideResult()
        (isOpen, isBeside, sketches, late) = (true, beside, all, nil)
        choose(n)
        changed()
    }

    func close() {
        guard isOpen else { return }
        (isOpen, source, sketches, late, window, read, readOf) = (false, nil, [], nil, nil, nil, "")
        (picked, point, typing, lit) = ([], nil, nil, .init())
    }

    func reset() { close(); ruled = [] }

    // Escape: one thing at a time
    func leave() { typing != nil ? typing = nil : point != nil ? point = nil : picked.isEmpty ? close() : pick(nil) }

    func choose(_ n: Int) {
        (chosen, window, lit, picked, point, typing, refused) = (n, nil, .init(), [], nil, nil, nil)
        readCode()
    }

    // a flat step in the list was clicked
    func open(_ step: CodeSteps.Step, beside: Bool = true) {
        guard let place = step.sketch, let workspace else { return }
        let rules = step.rules(in: workspace.text(step.file))
        Task {
            if rules != nil, ruled(step) == nil { await loadRuled() }
            if let n = ruled(step) {
                let same = ruled[n].isWritten(with: sketch) && source == nil  // the one chosen of several there stays
                source = nil
                return open(ruled, same ? chosen : n, beside: beside)
            }
            source = Source(step: step, place: place, isRuled: rules != nil)
            open([], 0, beside: beside)
        }
    }

    // MARK: - as the sizes and the code are now

    // one at a time, the latest next
    func changed() {
        again = true
        guard !asking else { return }
        asking = true
        Task {
            tries = 0
            while again {
                again = false
                source == nil ? await loadRuled() : await loadStep()
            }
            asking = false
        }
    }

    private func loadRuled() async {
        guard let workspace, let engine = workspace.engine, let (all, isOlder) = await engine.flatSketches(workspace.otherSizes, drafts: workspace.shownDrafts) else { return }
        let before = sketch
        ruled = all
        guard isOpen, source == nil else { return }
        guard !all.isEmpty else { return close() }
        // the one looked at stays chosen when another is added before it
        if !all.indices.contains(chosen) || !all[chosen].isWritten(with: before) { chosen = all.firstIndex { $0.isWritten(with: before) } ?? 0 }
        sketches = all
        if before?.sides.map(\.name) != sketch?.sides.map(\.name) { (picked, typing, lit) = ([], nil, .init()) }
        late = !isOlder ? nil : workspace.unsaved ? "Save the code to see its new rules" : "Compiling your code…"
        readCode()
    }

    private struct Drawing: Decodable { let sketches: [[FlatSketch.Side]]; let points: [[OutlinePoint]]; let isMore, isOlder: Bool }
    private struct Asked: Encodable { let at: StepSketch.Place; let values: [String: Double]; let typed: [String: String] }

    private func loadStep() async {
        guard let source, let workspace, let engine = workspace.engine else { return }
        let slow = Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { late = "Compiling its steps, this takes longest the first time" }
        }
        let answer: Engine.Answer<Drawing> = await engine.ask("/steps/sketch", Asked(at: source.place, values: workspace.values, typed: workspace.shownDrafts))
        slow.cancel()
        guard isOpen, self.source?.place == source.place else { return }
        switch answer {
        case .problem(let text):
            if again { break }
            if sketches.isEmpty { close(); workspace.say(text, good: false) } else { late = text }
        case .done(let made):
            // a number was written since: its points aren't where they were
            if tries < 20, made.points.joined().contains(where: { $0.isMoved(in: workspace.text($0.file)) }) {
                (again, tries) = (true, tries + 1)
                try? await Task.sleep(nanoseconds: 200_000_000)
                return
            }
            let step = workspace.steps.sketched(source.place) ?? source.step  // its line can be another now
            self.source?.step = step
            sketches = made.sketches.enumerated().map {
                FlatSketch(sides: $1, points: made.points[$0], of: "\(step.starts ? "" : "after ")\(step.title)", file: step.file, line: step.line, isRuled: source.isRuled, n: $0, count: made.sketches.count, isMore: made.isMore)
            }
            if !sketches.indices.contains(chosen) { chosen = 0 }
            if let point, sketch?.points.indices.contains(point) != true { self.point = nil }
            late = made.isOlder ? "Save the code to see its new shape" : nil
        }
    }

    // Asked again when the code or what the sketch is made of changes, not for another size
    private struct Look: Encodable { var sides: [OutlineRequest.Side]; var rules: [OutlineRequest.Place?] }
    private func sides(_ some: [FlatSketch.Side]) -> [OutlineRequest.Side] { some.compactMap { s in s.place.map { .init(name: s.name, kind: s.kind, at: $0) } } }

    private func readCode() {
        guard let sketch, !sketch.isPlain, let engine = workspace?.engine else { return (read, readOf) = (nil, "") }
        let look = Look(sides: sides(sketch.sides), rules: sketch.rules.map(\.place))
        let made = look.sides.map { "\($0.name) \($0.kind) \($0.at)" }.joined() + look.rules.map { "\($0 as Any)" }.joined()
        let asked = made + engine.files.map(\.text).joined()
        guard asked != readOf, look.sides.count == sketch.sides.count else { return }
        if !readOf.hasPrefix(made) { read = nil }
        (readOf, refused) = (asked, nil)
        Task {
            let answer: Engine.Answer<OutlineAnswer> = await engine.ask("/outline", look)
            guard readOf == asked else { return }
            if case .done(let done) = answer { (read, unread) = (done.read, nil) } else { (read, unread) = (nil, answer.problem) }
        }
    }

    // MARK: - what is clicked

    func click(_ hit: FlatSketchLayout.Hit?) {
        switch hit {
        case .edit(let edit): type(edit)
        case .look(let rule, _): look(atRule: rule)
        case .point(let n): open(point: n)
        case .side(let i):
            pick(i)
            if let side = sketch?.sides[i] { look(side.file, side.line) }
        case nil: pick(nil)
        }
    }

    func light(_ hit: FlatSketchLayout.Hit?) {
        var now = FlatSketchLayout.Lit()
        switch hit {
        case .look(_, let rule?): now = .init(sides: Set(sketch?.rules[rule].sides ?? []), rule: rule)
        case .side(let i): now.sides = [i]
        case .point(let n): now.point = n
        case .edit(let edit): now.sides = [edit.side]
        default: break
        }
        if lit != now { lit = now }
    }

    private func look(_ file: String?, _ line: Int?) {
        if let file, let line, workspace?.showCode == true { workspace?.revealCode(file, line: line - 1, quiet: true) }
    }
    func look(atRule n: Int) {
        guard let sketch, sketch.rules.indices.contains(n) else { return }
        let rule = sketch.rules[n], first = rule.sides.first.map { sketch.sides[$0] }
        look(rule.file ?? first?.file, rule.line ?? first?.line)
    }

    func pick(_ i: Int?) {
        point = nil
        guard sketch?.isPlain == false else { return }  // it has no rules to add to
        (typing, refused) = (nil, nil)
        picked = i.map { i in picked.contains(i) ? picked.filter { $0 != i } : (picked + [i]).suffix(2) } ?? []
    }

    // MARK: - a size typed where it is shown

    private func place(_ edit: Edit) -> OutlineAnswer.Place? {
        guard sizes.indices.contains(edit.side), let size = sizes[edit.side] else { return nil }
        return edit.name == nil ? size.number : size.pieces.first { $0.name == edit.name }?.at
    }
    private func key(_ at: OutlineAnswer.Place) -> String? { workspace?.places.first { $0.value.file == at.file && $0.value.line == at.line }?.key }

    func type(_ edit: Edit) {
        guard let workspace, sizes.indices.contains(edit.side), let size = sizes[edit.side] else { return }
        let at = place(edit) ?? size.line
        look(at.file, at.line + 1)
        // worked out from others, or there is typed code to save first
        guard at.old?.first?.isNumber == true, !workspace.unsaved else { return }
        (typing, picked) = (edit, [])
    }

    var typedNow: String {
        guard let typing, let at = place(typing), let old = at.old else { return "" }
        return key(at).flatMap { workspace?.values[$0] }.map(numberText) ?? old
    }

    func typed(_ text: String) {
        guard let typing, let at = place(typing), let workspace else { return }
        self.typing = nil
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), text != typedNow else { return }
        if let key = key(at) { return workspace.set(key, value, done: true) }
        guard let old = at.old, let column = at.column else { return }
        workspace.writeNumber { workspace.number(old, value, file: at.file, line: at.line, column: column) }
    }

    // MARK: - a point of the code

    func open(point n: Int) {
        guard let p = sketch?.points[n] else { return }
        point = n
        look(p.file, p.parts[0].line + 1)
    }

    func typed(_ text: String, part: Int) {
        guard let point, let workspace, let old = sketch?.points[point].parts[part] else { return }
        let typed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard typed != old.text, let value = Double(typed), value.isFinite, old.name != "r" || value >= 0 else { return }
        guard !workspace.unsaved else { return workspace.say("Save the code you are typing first", good: false) }
        // made when it is its turn: a number written before it on the same line moves it
        workspace.writeNumber { [self] in
            guard let p = sketch?.points.indices.contains(point) == true ? sketch?.points[point] : nil, p.parts.indices.contains(part), let column = p.parts[part].column,
                  let edit = workspace.number(p.parts[part].text, value, file: p.file, line: p.parts[part].line, column: column) else { return nil }
            sketches[chosen].points.write(edit.new, point: point, part: part)
            return edit
        }
    }

    // MARK: - a rule for the sides picked

    var offer: (choices: [FlatSketch.Choice], says: String, isBad: Bool)? {
        guard let sketch, !picked.isEmpty else { return nil }
        let sides = picked.map { sketch.sides[$0] }, isApart = Set(sides.map(\.file)).count > 1
        // made by the same code as another: that can't be called one thing
        let shared = sides.enumerated().first { n, s in sketch.sides.enumerated().contains { $0 != picked[n] && $1.place == s.place } }?.element
        let known = read.map { r in picked.map { r.sides[$0] } }, names = isApart || shared != nil ? nil : known.flatMap(FlatSketch.called)
        let can = names.map { sketch.choices(picked, called: $0) } ?? [], added = zip(names ?? [], known ?? []).filter { $0 != $1.called }.map(\.0)
        if let refused { return (can, refused, true) }
        if let unnamed = shared ?? (isApart ? nil : zip(sides, known ?? []).first { FlatSketch.called([$1]) == nil }?.0) {
            return ([], "\(unnamed.name) can't be given a name in the code: it is made in a list, a loop or a longer line", false)
        }
        if read == nil, !isApart { return ([], unread ?? "", false) }
        if can.isEmpty { return ([], "No rule fits these two", false) }
        return (can, !added.isEmpty ? "A rule names it in the code: let \(added.joined(separator: ", let "))" : picked.count == 1 ? "Click another side for a rule between the two"
                    : sketch.solved && sketch.ways == 0 ? "All is decided already: take another rule out for a new one" : "", false)
    }

    private struct Add: Encodable { let sides: [OutlineRequest.Side]; let names: [String]; let rule, code: String }

    func add(_ choice: FlatSketch.Choice) {
        guard let sketch, let read, let workspace, !isAdding, let names = FlatSketch.called(picked.map { read.sides[$0] }), let file = sketch.sides[picked[0]].file else { return }
        guard !workspace.unsaved else { return refused = "Save the code you are typing first" }
        isAdding = true
        let sides = sides(picked.map { sketch.sides[$0] })
        Task {
            let problem = await workspace.change { engine in
                let answer: Engine.Answer<OutlineAnswer> = await engine.ask("/outline/rule", Add(sides: sides, names: names, rule: choice.code, code: workspace.text(file)))
                guard case .done(let done) = answer, let added = done.added else { return answer.problem ?? "Something went wrong" }
                workspace.remember(CodeEdit(file: added.file, at: added.at, remove: added.remove, insert: added.insert))
                await engine.reload()
                if workspace.showCode { workspace.revealCode(added.file, line: added.shown, quiet: true) }
                return nil
            }
            isAdding = false
            if let problem { refused = problem } else { pick(nil); late = "Compiling your code…" }
        }
    }
}
