import AppKit
import simd
import StudioCore
import SwiftUI

// Faces pulled out or pushed in on the model, as in the browser's push-pull.js: a click takes a face, then its arrow or the face
// is dragged. What moves it is a number: a size, changed as its slider would, or one written in the code. Or the face goes alone,
// and letting go writes an `.extrude` or a `.cut` with its outline (StudioCore's PushPullEdit)
@MainActor
final class PushTool: ObservableObject, ModelTool {
    typealias P = SIMD3<Double>
    typealias Alone = PushPullEdit.Face

    // a number that moves the face
    struct Choice: Identifiable {
        enum Kind { case size(Report.Value), constant, number(PushPullEdit.Number) }
        let id, name: String
        let kind: Kind
        let value: Double, likely: Bool  // on the line that made it, or in its struct
        var rate = 0.0, moves = 0.0  // mm it goes for one more; how much surface changes
        var number: PushPullEdit.Number? { if case .number(let number) = kind { number } else { nil } }
        var title: String { number.map { "\(name) \($0.text), line \($0.line + 1)" } ?? name }

        // the one that moves the least besides the face comes first, and a name before a number
        func comes(before other: Choice) -> Bool {
            moves > 1.02 * other.moves ? false : other.moves > 1.02 * moves ? true : number == nil && other.number != nil
        }
    }
    enum Chosen: Equatable { case alone, number(String) }

    let whole: String? = "Push and pull"
    @Published private(set) var isOn = false
    @Published private(set) var text = ""
    @Published private(set) var isBad = false
    @Published private(set) var face: PulledFace?
    @Published private(set) var all: [Choice] = []
    @Published private(set) var alone: Result<Alone, ConfigError>?  // the face in letCAD's words, or why it can't go alone
    @Published private(set) var chosen: Chosen?
    @Published private(set) var shift = 0.0  // how far it went
    @Published private(set) var busy = false
    @Published var amount = 0.0  // the number, or how far the face goes

    private struct Drag { let start, out: P; let size, first, from, min, max: Double; let isWhole, isLevel: Bool; var value: Double }
    private weak var workspace: Workspace?
    private(set) var shown: String?
    private var turn = 0, drag: Drag?
    private var again: (at: P, value: Double)?  // where it goes, to take it once the model is built with it

    private var choice: Choice? { if case .number(let id) = chosen { all.first { $0.id == id } } else { nil } }
    private var rate: Double { choice?.rate ?? 1 }
    var unit: String { choice?.name ?? "By" }

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    // MARK: - on and off

    func toggle() { isOn ? stop() : start() }

    private func start() {
        guard workspace?.engine?.report != nil else { return }
        isOn = true
        clear()
        workspace?.took(self)
    }

    func stop() {
        guard isOn else { return }
        if drag != nil { letGo(keep: false) }
        isOn = false
        clear()
    }

    func pressed(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if isOn, event.keyCode == 53 { drag != nil ? letGo(keep: false) : stop(); return true }
        guard !(event.window?.firstResponder is NSText), workspace?.naming == nil else { return false }
        if isOn, event.keyCode == 36 || event.keyCode == 76, chosen != nil { apply(); return true }
        guard !event.modifierFlags.contains(.shift), event.charactersIgnoringModifiers?.lowercased() == "p", workspace?.engine?.report != nil else { return false }
        toggle()
        return true
    }

    private func tell(_ text: String, bad: Bool = false) { (self.text, isBad) = (text, bad) }

    private func clear(_ text: String? = nil, bad: Bool = false) {
        turn += 1
        (face, all, alone, chosen, shift, busy, drag, again) = (nil, [], nil, nil, 0, false, nil, nil)
        tell(text ?? "Click a face, then pull it out or push it in", bad: bad)
    }

    // another model is shown: the same face is taken again, where it went
    func modelChanged() {
        guard let id = workspace?.modelId, id != shown else { return }
        shown = id
        if isOn, drag == nil { takeAgain() }
    }

    private func takeAgain() {
        guard let was = face, let engine = workspace?.engine, let report = engine.report else { return }
        if let again, case .size(let size)? = choice?.kind, report.values.first(where: { $0.key == size.key })?.value != again.value { return }  // one from on the way there
        guard let faces = workspace?.edges.faces(of: was.part) else { return clear() }
        guard let triangle = PulledFace.triangle(of: faces, at: again?.at ?? was.at, out: was.out) else {
            // still the model before it: the one with it is to come
            if again != nil, engine.state?.building != nil || engine.state?.current != true || PulledFace.triangle(of: faces, at: was.at, out: was.out) != nil { return }
            return clear()
        }
        take(was.part, faces, again?.at ?? was.at, triangle)
    }

    func buildFailed() {
        if isOn, busy { clear("The model can't be built with that, ⌘Z puts it back", bad: true) }
    }

    // MARK: - the face

    func click(_ hit: Hit?, adding: Bool, twice: Bool) {
        guard isOn, !busy, drag == nil else { return }
        guard let hit, let faces = workspace?.edges.faces(of: hit.part) else { return clear() }
        take(hit.part, faces, hit.point, hit.triangle)
    }

    private func take(_ part: String, _ faces: PartFaces, _ point: P, _ triangle: Int) {
        clear("Finding what moves this face…")
        let face = PulledFace(faces, part: part, at: point, triangle: triangle), mine = turn
        self.face = face
        Task { await find(face, faces, triangle, mine) }
    }

    private struct Asked: Encodable { let owner: String; var file: String?; var line: Int?; var face: Alone? }
    private struct Look: Decodable { let numbers: [PushPullEdit.Number]; let look: HoleEdit.Look?; let problem: String? }

    // what moves it: the numbers are tried one by one, the likely ones first, and it can go alone
    private func find(_ face: PulledFace, _ faces: PartFaces, _ triangle: Int, _ mine: Int) async {
        guard let workspace, let engine = workspace.engine else { return }
        func wait(_ ms: UInt64) async -> Bool { try? await Task.sleep(nanoseconds: ms * 1_000_000); return mine == turn }
        let owner = workspace.owner(of: face.part)?.name ?? "", at = [face.point.x, face.point.y, face.point.z]
        var made: Engine.PickAnswer?
        if case .answer(let answer) = await engine.pick(.init(values: workspace.values, pick: .init(file: nil, line: nil, part: face.part, points: [at], reach: 0.5, makes: true))) { made = answer }
        var found: Look?
        while found == nil {
            guard mine == turn else { return }
            let answer: Engine.Answer<Look> = await engine.ask("/pull", Asked(owner: owner, file: made?.file, line: made?.line))
            guard mine == turn else { return }
            if case .done(let look) = answer { found = look; break }
            guard let problem = answer.problem, problem.hasPrefix("Wait") else { return tell(answer.problem ?? "The builder isn't running", bad: true) }
            tell("Waiting for the model to be built…")
            guard await wait(500) else { return }
        }
        let alone = await alone(face, faces, triangle, owner, found!, mine)
        guard mine == turn else { return }
        self.alone = alone

        let sizes = workspace.engine?.report?.values.filter { !$0.toggle && $0.choices == nil } ?? []
        let named = sizes.map { Choice(id: $0.key, name: $0.field, kind: .size($0), value: workspace.values[$0.key] ?? $0.value, likely: $0.group == owner) }
            + (workspace.engine?.report?.constants ?? []).compactMap { constant in
                guard let mark = workspace.lets[constant.key], mark.value > 0, workspace.constant(constant.key, mark.value) != nil else { return nil }
                return Choice(id: constant.key, name: mark.field, kind: .constant, value: mark.value, likely: constant.group == owner)
            }
        let written = found!.numbers.map { Choice(id: $0.key, name: $0.name, kind: .number($0), value: Double($0.text) ?? 0, likely: $0.near) }
        var left = written.filter(\.likely) + named.filter(\.likely) + named.filter { !$0.likely } + written.filter { !$0.likely }
        var first: Date?, refused = 0
        while let next = left.first {
            guard workspace.names.shownModel != nil else { guard await wait(400) else { return }; continue }
            let result = await engine.nudge(next.id, next: left.dropFirst().prefix(8).map(\.id))
            guard mine == turn else { return }
            if case .notNow = result, refused < 40 {
                refused += 1
                guard await wait(400) else { return }
                continue
            }
            refused = 0
            left.removeFirst()
            if case .changes(let parts) = result {
                let shapes = parts.map { SizeSpots.Shape(part: $0.name, corners: $0.mesh.positions, rates: $0.rates) }
                if let rate = face.rate(shapes) {
                    var one = next
                    (one.rate, one.moves) = (rate, PulledFace.area(shapes))
                    all.insert(one, at: all.firstIndex { one.comes(before: $0) } ?? all.count)
                    first = first ?? Date()
                }
            }
            if chosen == nil {
                if let best = all.first, !left.contains(where: \.likely) || Date().timeIntervalSince(first!) > 4 { choose(.number(best.id)) }
                else { tell("Finding what moves this face… \(left.count) to try") }
            }
            // a number is only looked for further away when nothing else moves it
            if !all.isEmpty, left.allSatisfy({ $0.number != nil && !$0.likely }) { break }
        }
        guard chosen == nil else { return }
        switch alone {
        case _ where !all.isEmpty: choose(.number(all[0].id))
        case .success: choose(.alone)
        case .failure(let why): tell("No size moves this face, and it can't go alone: \(why)", bad: true)
        }
    }

    private func alone(_ face: PulledFace, _ faces: PartFaces, _ triangle: Int, _ owner: String, _ found: Look, _ mine: Int) async -> Result<Alone, ConfigError> {
        guard !owner.isEmpty else { return .failure(ConfigError("\(partLabel(face.part)) isn't made by a struct of its own")) }
        guard found.problem == nil else { return .failure(ConfigError("the body of \(owner) isn't one solid with its modifiers")) }
        guard face.isFlat else { return .failure(ConfigError("it is round")) }
        var axes = PartAxes.model
        if let look = found.look, look.turns {
            // it is asked of the program, which may be made just now
            var tries = 0
            while true {
                do {
                    guard let found = try await workspace?.axes(of: face.part, faces, mirrors: look.mirrors, to: "pull") else { return .failure(ConfigError("its part is turned on the model")) }
                    axes = found
                    break
                } catch {
                    tries += 1
                    guard tries < 20, mine == turn else { return .failure(ConfigError("its part's sides aren't known yet, click it again")) }
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        }
        do { return .success(try face.alone(faces, triangle: triangle, axes: axes)) } catch { return .failure(error as? ConfigError ?? ConfigError("\(error)")) }
    }

    func choose(_ to: Chosen) {
        guard !busy, drag == nil else { return }
        (chosen, shift) = (to, 0)
        amount = choice?.value ?? 0
        explain()
    }

    private func explain() {
        guard let face else { return }
        guard let choice else { return tell("Pull the arrow or the face: only this face moves\(workspace?.owner(of: face.part)?.also ?? "")") }
        let what = choice.number.map { "the \($0.text) on line \($0.line + 1)" } ?? choice.name
        let other = abs(abs(choice.rate) - 0.5) < 0.02 && face.isFlat ? ", the other side too" : choice.moves > 1.3 * face.area ? ", other faces too" : ""
        tell("Pull the arrow or the face: \(what) changes\(other)")
    }

    // MARK: - on the screen

    // the camera is somewhere else
    func looked() { if face != nil { objectWillChange.send() } }

    private var offset: P { face.flatMap { workspace?.offsets[$0.part] }.map(P.init) ?? P() }

    struct Drawn { let face, walls, shaft, head, grip: Path }  // grip: what can be dragged
    var drawn: Drawn? {
        guard isOn, let face, let eye = workspace?.names.eye else { return nil }
        let by = face.out * shift, offset = offset
        // those seen from outside: their corners go the other way round on the screen, where y is down
        func isOut(_ p: [CGPoint]) -> Bool { p.indices.reduce(0) { $0 + p[$1].x * p[($1 + 1) % p.count].y - p[($1 + 1) % p.count].x * p[$1].y } < 0 }
        func path(_ shapes: [[P]]) -> Path {
            Path { path in
                for p in shapes.map({ $0.map { eye.screen($0 + offset) } }) where isOut(p) { path.addLines(p); path.closeSubpath() }
            }
        }
        // a round face changes its size as it goes, which only the model itself shows
        let flat = face.isFlat || shift == 0 ? path(stride(from: 0, to: face.corners.count - 2, by: 3).map { i in (0..<3).map { face.corners[i + $0] + by } }) : Path()
        let walls = chosen == .alone && shift != 0 ? path(face.rim.map { [$0.from, $0.to, $0.to + by, $0.from + by] }) : Path()
        guard chosen != nil, !busy else { return Drawn(face: flat, walls: walls, shaft: Path(), head: Path(), grip: Path()) }
        let at = face.at + by + offset, pixel = eye.pixel(at), side = simd_cross(face.out, at - eye.at), long = simd_length(side)
        let wide = long > 1e-9 ? side / long * pixel : P()
        func point(_ out: Double, _ aside: Double = 0) -> CGPoint { eye.screen(at + face.out * out * pixel + wide * aside) }
        let shaft = Path { $0.addLines([point(0), point(36)]); $0.addEllipse(in: CGRect(x: point(0).x - 1.5, y: point(0).y - 1.5, width: 3, height: 3)) }
        let head = Path { $0.addLines([point(50), point(34, 6.5), point(34, -6.5)]); $0.closeSubpath() }
        let round = (0..<12).map { i in CGPoint(x: point(0).x + 9 * cos(Double(i) * .pi / 6), y: point(0).y + 9 * sin(Double(i) * .pi / 6)) }  // seen from above it is only this
        var grip = flat
        // all the same way round, or where they overlap would be a gap
        for p in [[point(-4, 11), point(54, 11), point(54, -11), point(-4, -11)], round] { grip.addLines(isOut(p) ? p : p.reversed()); grip.closeSubpath() }
        return Drawn(face: flat, walls: walls, shaft: shaft, head: head, grip: grip)
    }

    // MARK: - pulling it

    // how far out the pointer is; seen from straight above, up on the screen is out
    private func along(_ p: CGPoint, _ start: P, _ out: P, _ size: Double, _ isLevel: Bool) -> Double {
        guard !isLevel, let eye = workspace?.names.eye else { return -p.y * size }
        return SizeNames.along(p, start, out, eye)
    }

    private func begin(at p: CGPoint?) -> Bool {
        guard drag == nil, !busy, let face, let chosen, let workspace, let eye = workspace.names.eye, workspace.savedForNames() else { return false }
        var from = 0.0, limits = (low: 0.01, high: Double.infinity, isWhole: false)
        switch choice?.kind {
        case .size(let size):
            (from, limits) = (workspace.values[size.key] ?? size.value, (size.min, size.max, size.whole == true))
            workspace.slide(true)
        case .constant, .number:
            guard edit(choice!.value) != nil else { tell("The code changed meanwhile, click the face again", bad: true); return false }
            from = choice!.value
        case nil:
            guard chosen == .alone else { return false }
            limits.low = 0.1 - face.deep
        }
        let start = face.at + face.out * shift + offset, size = eye.pixel(start)
        let isLevel = 1 - pow(simd_dot(face.out, simd_normalize(start - eye.at)), 2) < 0.03
        drag = Drag(start: start, out: face.out, size: size, first: p.map { along($0, start, face.out, size, isLevel) } ?? 0, from: from, min: limits.low, max: limits.high,
                    isWhole: limits.isWhole, isLevel: isLevel, value: from)
        return true
    }

    // the number in the code with another value
    private func edit(_ value: Double) -> NumberEdit? {
        guard let choice, let workspace else { return nil }
        guard let at = choice.number else { return workspace.constant(choice.id, value) }
        return workspace.number(at.text, value, file: at.file, line: at.line, column: at.column)
    }

    // held at one point of the view, and pulled to another
    func drag(from start: CGPoint, to end: CGPoint, fine: Bool) {
        guard drag != nil || begin(at: start), let drag else { return }
        // steps that suit how near the model is: about a point or two each
        let step = drag.isWhole ? 1 : fine ? 0.1 : [0.1, 0.5, 1, 5].first { $0 >= drag.size * 0.7 / abs(rate) } ?? 10
        let by = along(end, drag.start, drag.out, drag.size, drag.isLevel) - drag.first
        set((((drag.from + by / rate) / step).rounded() * step * 1e6).rounded() / 1e6)
    }

    // the number or the distance, as far as it goes
    private func set(_ wanted: Double) {
        guard let was = drag else { return }
        let value = min(was.max, max(was.min, wanted))
        guard value != was.value else { return }
        drag!.value = value
        (shift, amount) = ((value - was.from) * rate, (value * 1000).rounded() / 1000)
        switch choice?.kind {
        case .size(let size): workspace?.set(size.key, value, done: false)
        case .constant, .number: workspace?.tryNumber(edit(value))
        case nil: break
        }
        let end = value == wanted ? "" : choice.map { ". \($0.name) stops at \(numberText(amount))" + (value <= 0.01 ? "" : ", the end of its slider") } ?? ", as deep as the part is"
        tell(far + end)
    }
    private var far: String { "\(numberText((abs(shift) * 1000).rounded() / 1000)) mm \(shift < 0 ? "in" : "out")" }

    func letGo(keep: Bool = true) {
        guard let was = drag, let face, let workspace else { return }
        let choice = choice, keep = keep && was.value != was.from
        drag = nil
        if keep { (busy, again) = (true, (face.at + face.out * shift, was.value)) }
        switch choice?.kind {
        case .size(let size):
            if !keep { workspace.set(size.key, was.from, done: false) }
            workspace.slide(false)
        case .constant, .number:
            if keep, let edit = edit(was.value) { workspace.writeNumber { edit } } else { workspace.tryNumber(nil) }
        case nil: break
        }
        guard keep else {
            (shift, amount) = (0, was.from)
            return explain()
        }
        tell("\(far). ⌘Z puts it back")
        if choice == nil { Task { await write() } } else { takeAgain() }  // the model may have it already
    }

    // the face alone
    private func write() async {
        guard let face, case .success(var alone) = alone, let workspace, let owner = workspace.owner(of: face.part)?.name else { return }
        alone.by = (shift * 1000).rounded() / 1000
        let mine = turn
        guard let problem = await workspace.write(Asked(owner: owner, face: alone), to: "/pull"), mine == turn else { return }
        (busy, again, shift, amount) = (false, nil, 0, 0)
        tell(problem, bad: true)
    }

    // as it is typed
    func apply() {
        guard amount.isFinite, begin(at: nil), let drag else { return }
        if choice != nil, amount <= 0, drag.min > 0 {
            letGo(keep: false)
            return tell("\(unit) has to be more than 0", bad: true)
        }
        set(drag.isWhole ? amount.rounded() : amount)
        letGo()
    }
}

// the face and its arrow over the model, to drag. Anywhere else the mouse goes through to the model
struct PushOverlay: View {
    @ObservedObject var tool: PushTool
    let offsets: [String: SIMD3<Float>]  // it is drawn again when the model is exploded

    var body: some View {
        if let drawn = tool.drawn {
            let orange = Theme.color(0xf97316, 0xf97316)
            ZStack {
                drawn.walls.fill(tool.shift < 0 ? Theme.color(0xdc2626, 0xdc2626) : orange).opacity(0.3)
                drawn.face.fill(orange.opacity(0.5))
                drawn.shaft.stroke(orange, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                drawn.head.fill(orange)
            }
            .allowsHitTesting(false)
            Rectangle().fill(.clear)
                .contentShape(drawn.grip)
                .onContinuousHover(coordinateSpace: .named(NamesOverlay.space)) { hover in
                    if case .active(let at) = hover, tool.chosen != nil, drawn.grip.contains(at) { NSCursor.resizeUpDown.set() } else { NSCursor.arrow.set() }
                }
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(NamesOverlay.space))
                    .onChanged { if $0.translation != .zero { tool.drag(from: $0.startLocation, to: $0.location, fine: NSEvent.modifierFlags.contains(.shift)) } }
                    .onEnded { _ in tool.letGo() })
        }
    }
}

// what moves the face, and how far: along the bottom of the model while the tool is on
struct PushBar: View {
    @ObservedObject var tool: PushTool

    var body: some View {
        if tool.isOn {
            VStack(alignment: .leading, spacing: 10) {
                Text(tool.text).font(Theme.small).foregroundStyle(tool.isBad ? Theme.bad : Theme.text).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    if let chosen = tool.chosen {
                        Menu(title(chosen)) {
                            ForEach(tool.all) { one in Button(one.title) { tool.choose(.number(one.id)) } }
                            switch tool.alone {
                            case .success: Button("Only this face") { tool.choose(.alone) }
                            case .failure(let why): Button("Only this face: \(String(describing: why))") {}.disabled(true)
                            case nil: EmptyView()
                            }
                        }
                        .fixedSize().disabled(tool.busy).help("The number of your code that moves this face, or the face alone")
                        Text(tool.unit).font(Theme.small).foregroundStyle(Theme.label)
                        TextField("", value: $tool.amount, format: .number.precision(.fractionLength(0...3)))
                            .textFieldStyle(.roundedBorder).frame(width: 64).onSubmit(tool.apply).disabled(tool.busy).accessibilityLabel("Size in mm")
                        Text("mm").font(Theme.small).foregroundStyle(Theme.label)
                    }
                    Spacer(minLength: 0)
                    Button("Done") { tool.stop() }.buttonStyle(WebButton()).fixedSize().help("Esc")
                    if tool.chosen != nil {
                        Button("Apply") { tool.apply() }.buttonStyle(WebButton(primary: true)).fixedSize().help("Return").disabled(tool.busy).opacity(tool.busy ? 0.5 : 1)
                    }
                }
            }
            .frame(maxWidth: 440)
            .panel()
        }
    }

    private func title(_ chosen: PushTool.Chosen) -> String {
        if case .number(let id) = chosen, let one = tool.all.first(where: { $0.id == id }) { one.title } else { "Only this face" }
    }
}
