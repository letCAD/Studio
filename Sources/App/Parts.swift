import AppKit
import simd
import StudioCore
import SwiftUI

// Changes to whole parts: their name, another one, one less. The server works them out and writes them in the code, as for
// the browser page; here are the menu, the name that is typed, and what the window goes on showing after

// an entry of a part's menu, for the list of parts and the model
struct PartAction: Identifiable {
    let title: String
    var icon: String?  // shapes of a WebIcon
    var enabled = true
    var inside: [PartAction] = []  // a menu of its own
    var isDivider = false
    var run: () -> Void = {}
    var id: String { title }
    static func divider(_ n: Int) -> PartAction { PartAction(title: "divider \(n)", isDivider: true) }
}

// a name to type, for a part that is new or gets another one
struct NameAsked: Identifiable {
    let id = UUID()
    let title, button: String
    let name: String  // to start typing from
    let save: (String) async -> String?  // gives what is wrong, or nothing
}

// what a change to the parts did, for ⌘Z
struct PartsStep {
    let edits: [FileEdit]
    var parts: [String: String] = [:]  // the names before and after
    var labels: [String: String] = [:]
    var asked: Int?  // the request whose answer it is
    var moved: (parts: [String], by: SIMD3<Double>)?  // where they stand meanwhile
    var step: StepsTool.Wrote?  // the one it added while the part was stepped back
}

struct EditsAsked: Encodable { let edits: [FileEdit]; let parts: [String: String]; let back: Bool }

// what a shape tool wrote, for undo, and where
struct Written: Decodable {
    let edits: [FileEdit]
    let file, find: String
}

extension Workspace {
    func actions(for part: Report.Part) -> [PartAction] {
        guard let report = engine?.report else { return [] }
        let name = part.name, isReference = report.references.contains { $0.name == name }, whole = isolated == nil
        let mirrors = [("Left or Right", CopyRequest.Axis.x, 0), ("Front or Back", .y, 1), ("Above or Below", .z, 2)]
        return [
            PartAction(title: isolatedPart == name ? "Show All" : "Isolate", icon: WebIcon.isolate) { self.isolate(part: name) },
            PartAction(title: "Show Its Code", icon: WebIcon.code) { self.revealCode(of: name, opening: true) },
            .divider(1),
            PartAction(title: "Rename…", icon: WebIcon.rename) { self.askName(of: name) },
            PartAction(title: "Duplicate", icon: WebIcon.duplicate, enabled: whole) { self.duplicate(name) },
            // in the middle, the mirrored one would be in it
            PartAction(title: "Mirror", icon: WebIcon.mirror, enabled: whole, inside: mirrors.map { title, axis, n in
                PartAction(title: title, enabled: !self.isAcrossMiddle(name, axis: n)) { self.copy(name, .mirror(axis: axis)) }
            }),
            PartAction(title: "Repeat…", icon: WebIcon.repeated, enabled: whole && steps.allows(whole: true)) { self.repeater.open(name) },
            PartAction(title: isReference ? "Make This Part" : "Use as Reference Only", icon: WebIcon.cube, enabled: whole) { self.refer(name) },
            PartAction(title: "Delete", icon: WebIcon.bin, enabled: whole) { self.delete(name) },
            .divider(2),
        ] + tests.actions(for: name) + (isReference ? [] : [PartAction(title: "Export 3MF…", icon: WebIcon.save, enabled: !report.draft) { self.export(part, as: "3mf") }]) + [  // for slicers, so only what is printed
            PartAction(title: "Export STL…", icon: WebIcon.save, enabled: !report.draft) { self.export(part, as: "stl") },
            PartAction(title: "Export STEP…", icon: WebIcon.save, enabled: !report.draft) { self.export(part, as: "step") },
        ]
    }

    // MARK: - a name

    private func askName(of part: String) {
        Task {
            guard let engine else { return }
            let answer: Engine.Answer<RenameAnswer> = await engine.ask("/rename", ["part": part])
            switch answer {
            case .problem(let problem): say("\(partLabel(part)) can't be renamed. \(problem)", good: false)
            case .done(let now): naming = NameAsked(title: "Rename \(partLabel(part))", button: "Rename", name: now.name ?? part) { await self.rename(part, to: $0) }
            }
        }
    }

    func rename(_ part: String, to name: String) async -> String? {
        await change { engine in
            let answer: Engine.Answer<RenameAnswer> = await engine.ask("/rename", ["part": part, "to": name])
            guard case .done(let done) = answer else { return answer.problem }
            guard let rename = done.rename else { return nil }  // the same name
            self.remember(PartsStep(edits: rename.edits, parts: rename.parts, labels: rename.labels))
            if let file = self.file { self.file = rename.files[file] ?? file }
            if !rename.notes.isEmpty { self.say(rename.notes.joined(separator: ". ")) }
            return nil
        }
    }

    // MARK: - a new one

    func askToAdd(_ shape: AddRequest.Shape) {
        guard isolated == nil else { return say("Show all parts first, then add one", good: false) }
        Task {
            guard let engine else { return }
            let answer: Engine.Answer<AddAnswer> = await engine.ask("/add", [String: String]())
            switch answer {
            case .problem(let problem): say("A part can't be added. \(problem)", good: false)
            case .done(let free):
                naming = NameAsked(title: "Add a \(shape.rawValue)", button: "Add", name: free.names?[shape.rawValue] ?? "") { await self.add(shape, called: $0) }
            }
        }
    }

    func add(_ shape: AddRequest.Shape, called name: String) async -> String? {
        struct Asked: Encodable { let shape: AddRequest.Shape; let name: String; let right: Double }
        return await change { engine in
            let right = engine.meshes.values.compactMap(\.box).map(\.high.x).max() ?? 0
            let answer: Engine.Answer<AddAnswer> = await engine.ask("/add", Asked(shape: shape, name: name, right: Double(right)))
            guard case .done(let done) = answer, let added = done.added else { return answer.problem }
            self.remember(PartsStep(edits: added.edits))
            self.coming = added.part
            await engine.reload()
            self.revealCode(added.file)
            return nil
        }
    }

    // beside it where there is room, else beside the model
    private func duplicate(_ part: String) {
        guard let engine, let box = engine.meshes[part]?.box else { return }
        let up5 = { (value: Float) in (value / 5).rounded(.up) * 5 }
        let by = up5(box.high.x - box.low.x + 10), step = SIMD3<Float>(by, 0, 0), others = engine.meshes.values.compactMap(\.box)
        let isFree = !others.contains { other in
            (0..<3).allSatisfy { other.low[$0] <= box.high[$0] + step[$0] && other.high[$0] >= box.low[$0] + step[$0] }
        }
        copy(part, .duplicate(by: Double(isFree ? by : up5((others.map(\.high.x).max() ?? 0) + 10 - box.low.x))))
    }

    func copy(_ part: String, _ way: CopyRequest.Way) {
        Task {
            if let problem = await copied(part, way) { say("\(partLabel(part)) isn't copied. \(problem)", good: false) }
        }
    }

    func copied(_ part: String, _ way: CopyRequest.Way) async -> String? {
        await change { engine in
            let answer: Engine.Answer<CopyAnswer> = await engine.ask("/copy", CopyAsked(part: part, way: way))
            guard case .done(let done) = answer, let made = done.made else { return answer.problem }
            self.remember(PartsStep(edits: made.edits))
            self.coming = made.part == part ? nil : made.part  // of a pattern none is selected, to see them all
            await self.show(made.place)
            return nil
        }
    }

    // MARK: - somewhere else

    // the parts are drawn there until the model is built with it. Gives which shift it is
    func shift(_ parts: [String], by: SIMD3<Double>) -> Int {
        tokens += 1
        shifts.append(Shift(id: tokens, parts: parts, by: by))
        return tokens
    }

    // it is in the code: the models shown before don't have it, the one that is on its way to the window neither
    private func written(_ shift: Int) {
        guard let n = shifts.firstIndex(where: { $0.id == shift }), let engine else { return }
        shifts[n].on = Set([engine.report?.id, engine.state?.current == false ? engine.state?.report?.id : nil].compactMap { $0 })
        if engine.state?.current != false, engine.state?.report?.id == engine.report?.id { shifts.remove(at: n) }  // built already
    }

    func move(_ part: String, by: SIMD3<Double>, _ shift: Int) async -> String? {
        struct Asked: Encodable { let part: String; let by: [Double] }
        let problem = await change { engine in
            let answer: Engine.Answer<MoveAnswer> = await engine.ask("/move", Asked(part: part, by: [by.x, by.y, by.z]))
            guard case .done(let done) = answer, let moved = done.moved else { return answer.problem }
            self.remember(PartsStep(edits: moved.edits, moved: self.shifts.first { $0.id == shift }.map { ($0.parts, by) }))
            await self.show(moved.place)
            self.written(shift)
            return nil
        }
        if problem != nil { shifts.removeAll { $0.id == shift } }
        return problem
    }

    // ⌘Z put them back, or ⇧⌘Z there again
    func moved(_ step: PartsStep, back: Bool) {
        if let moved = step.moved { written(shift(moved.parts, by: back ? -moved.by : moved.by)) }
    }

    private func isAcrossMiddle(_ part: String, axis: Int) -> Bool {
        guard let box = engine?.meshes[part]?.box else { return true }
        return box.low[axis] < -1e-3 && box.high[axis] > 1e-3
    }

    // MARK: - one less, or only for reference

    func delete(_ part: String) {
        Task {
            let problem = await change { engine in
                let answer: Engine.Answer<DeleteAnswer> = await engine.ask("/delete", ["part": part])
                guard case .done(let done) = answer else { return answer.problem }
                guard let deleted = done.deleted else {
                    if let place = done.place { await self.show(place) }  // the code that still uses it
                    return done.problem
                }
                self.remember(PartsStep(edits: deleted.edits))
                self.selected = nil
                await engine.reload()
                self.revealCode(deleted.shows, find: "Assembly {")
                // a pattern makes several in one line
                let what = deleted.parts.count > 1 ? "all \(deleted.parts.count) copies of \(partLabel(part).replacing(#/ [0-9]+$/#, with: ""))" : partLabel(part)
                self.say("Deleted \(what). ⌘Z brings it back")
                return nil
            }
            if let problem { say("\(partLabel(part)) isn't deleted. \(problem)", good: false) }
        }
    }

    func refer(_ part: String) {
        Task {
            let problem = await change { engine in
                let answer: Engine.Answer<ReferenceAnswer> = await engine.ask("/reference", ["part": part])
                guard case .done(let done) = answer, let changed = done.changed else { return answer.problem }
                self.remember(PartsStep(edits: changed.edits))
                await self.show(changed.place)
                self.say((["\(partLabel(part)) is now \(changed.isReference ? "only for reference" : "a part you make"). ⌘Z undoes it"] + changed.notes).joined(separator: ". "))
                return nil
            }
            if let problem { say("\(partLabel(part)) isn't changed. \(problem)", good: false) }
        }
    }

    // MARK: - what they share

    // one change after the other, once what is typed and slid is in the files. Gives what is wrong, or nothing
    func change(_ work: @escaping (Engine) async -> String?) async -> String? {
        var problem: String?
        await inOrder { [self] in
            guard let engine else { return }
            problem = await saveAll()
            await tests.allSaved()
            if problem == nil { problem = await work(engine) }
            await engine.reload()
            refreshShared()
            loadFolders()
        }.value
        return problem
    }

    // a call in the code of a part: a chamfer, a rounding or a hollow. owner: it goes after the step that part is shown at
    func write(_ asked: some Encodable, to path: String, in owner: String? = nil) async -> String? {
        return await change { engine in
            var wrote: StepsTool.Wrote?
            if let owner { wrote = await self.steps.writing(in: owner) }
            let answer: Engine.Answer<Written> = await engine.ask(path, asked)
            guard case .done(let done) = answer else {
                if wrote != nil { self.steps.wroteNothing() }
                return answer.problem
            }
            self.remember(PartsStep(edits: done.edits, step: wrote))
            await engine.reload()
            if self.showCode { self.revealCode(done.file, find: done.find) }
            return nil
        }
    }

    // what a language model wrote, one step of ⌘Z. Gives what is wrong, or nothing
    func write(_ answer: Asking.Answer, id: Int) async -> String? {
        guard let engine else { return "The builder isn't running" }
        if let problem = await engine.send(EditsAsked(edits: answer.edits, parts: [:], back: false), to: "/edits") { return problem }
        remember(PartsStep(edits: answer.edits, asked: id))
        await engine.reload()
        if let file = answer.files.first(where: { $0.kind != "deleted" }) { revealCode((file.name as NSString).lastPathComponent) }
        if !engine.files.contains(where: { $0.name == file }) { file = engine.files.first?.name }
        return nil
    }

    private func show(_ place: DeleteAnswer.Place) async {
        await engine?.reload()
        revealCode(place.file, line: place.line - 1)
    }

    // the model with the new names is about to be shown: what is hidden, alone, see-through or selected stays so
    func follow(_ step: PartsStep, back: Bool) {
        let turned = { (names: [String: String]) in back ? Dictionary(names.map { ($1, $0) }, uniquingKeysWith: { a, _ in a }) : names }
        let parts = turned(step.parts), labels = turned(step.labels)
        selected = selected.map { parts[$0] ?? $0 }
        hidden = Set(hidden.map { parts[$0] ?? $0 })
        layersSet = Dictionary(layersSet.map { (labels[$0] ?? $0, $1) }, uniquingKeysWith: { a, _ in a })
        layerClear = Dictionary(layerClear.map { (labels[$0] ?? $0, $1) }, uniquingKeysWith: { a, _ in a })
        keepIsolated(parts: parts, labels: labels)
    }
}

extension Mesh {
    var box: (low: SIMD3<Float>, high: SIMD3<Float>)? {
        guard let first = positions.first else { return nil }
        return positions.reduce((first, first)) { (simd_min($0.0, $1), simd_max($0.1, $1)) }
    }
}

// the entries of a part's menu, as SwiftUI's and as AppKit's
struct PartMenu: View {
    let actions: [PartAction]

    var body: some View {
        ForEach(actions) { action in
            if action.isDivider {
                Divider()
            } else if action.inside.isEmpty {
                row(action)
            } else {
                Menu { ForEach(action.inside) { row($0) } } label: { label(action) }
                .disabled(!action.enabled)
            }
        }
        .labelStyle(.titleAndIcon)
    }

    private func row(_ action: PartAction) -> some View { Button(action: action.run) { label(action) }.disabled(!action.enabled) }

    @ViewBuilder private func label(_ action: PartAction) -> some View {
        if let icon = action.icon { Label { Text(action.title) } icon: { Image(nsImage: WebIcon.menu(icon)) } } else { Text(action.title) }
    }
}

final class ActionMenu: NSMenu {
    private final class Item: NSMenuItem {
        var run: () -> Void = {}
        @objc func pressed() { run() }
    }

    convenience init(_ actions: [PartAction]) {
        self.init(title: "")
        autoenablesItems = false
        for action in actions {
            if action.isDivider { addItem(.separator()); continue }
            let item = Item(title: action.title, action: #selector(Item.pressed), keyEquivalent: "")
            item.target = item
            item.run = action.run
            item.isEnabled = action.enabled
            item.image = action.icon.map(WebIcon.menu)
            if !action.inside.isEmpty { item.submenu = ActionMenu(action.inside) }
            addItem(item)
        }
    }
}

// types a part's name; what is wrong with it is said below, and it can be typed again
struct NameSheet: View {
    let asked: NameAsked
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(asked.title).font(.headline)
            TextField("Name", text: $name).onSubmit(save)
            if let problem { Text(problem).font(Theme.small).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(asked.button, action: save).keyboardShortcut(.defaultAction)
            }
        }
        .disabled(busy)
        .padding(20)
        .frame(width: 320)
        .onAppear { name = asked.name }
    }

    private func save() {
        guard !busy, !name.isEmpty else { return }
        busy = true
        Task {
            problem = await asked.save(name)
            busy = false
            if problem == nil { dismiss() }
        }
    }
}
