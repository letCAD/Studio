import AppKit
import simd
import StudioCore
import SwiftUI

// Parts moved by dragging them, as in the browser's move.js: along the surface a part is taken by, or one way by an arrow. It stops
// where it meets another part (StudioCore's PartStops), and letting go writes it on the part's line in the assembly
@MainActor
final class MoveTool: ObservableObject, HoldTool {
    typealias P = SIMD3<Double>

    private struct Drag {
        let part: String, axis: Int?, plane: Int  // along the arrow of an axis, or in the plane square to one
        let origin, from: P, start: CGPoint
        var look: MoveAnswer.Look?, stops: PartStops?, met: [PartStops.Stop] = []
        var by = P(), moves = false, ended = false
        var last: (at: CGPoint, freely: Bool)?
        var parts: [String] { [part] + (look?.with ?? []) }
        var axes: [Int] { axis.map { [$0] } ?? [0, 1, 2].filter { $0 != plane } }
    }

    @Published private(set) var isOn = false
    @Published private(set) var text = ""
    @Published private(set) var isBad = false
    @Published private(set) var chosen: String?  // the part with the arrows
    @Published private var drag: Drag?
    private(set) var shown: String?
    let whole: String? = "Move"
    private weak var workspace: Workspace?
    private var looks: [String: Task<Engine.Answer<MoveAnswer>, Never>] = [:]  // by part, as the code is now
    private var writing: Task<Void, Never>?, turn = 0
    private var known: [String: PartStops.Part] = [:]  // of the model shown

    private static let idle = "Drag a part to move it, or click it for arrows that move it one way. Hold ⌥ to move it freely"

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    // MARK: - on and off

    func toggle() { isOn ? stop() : start() }

    private func start() {
        guard let workspace, workspace.engine?.report != nil else { return }
        (isOn, looks) = (true, [:])
        tell(Self.idle)
        workspace.took(self)
        guard isOn else { return }
        // a part is moved among the others, where they are put together
        if workspace.isolated != nil { workspace.isolate() }
        workspace.exploder.together()
        workspace.hideSketch()
    }

    func stop() {
        guard isOn else { return }
        turn += 1
        (isOn, drag, chosen) = (false, nil, nil)
    }

    func pressed(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        if isOn, event.keyCode == 53 { drag != nil ? letGo(keep: false) : stop(); return true }
        guard event.modifierFlags.isDisjoint(with: [.option, .shift]), event.charactersIgnoringModifiers?.lowercased() == "m",
              !(event.window?.firstResponder is NSText), workspace?.naming == nil, workspace?.engine?.report != nil else { return false }
        toggle()
        return true
    }

    private func tell(_ text: String, bad: Bool = false) { (self.text, isBad) = (text, bad) }

    func modelChanged() {
        guard let id = workspace?.modelId, id != shown else { return }
        (shown, known, looks) = (id, [:], [:])
        if let chosen, workspace?.engine?.meshes[chosen] == nil { self.chosen = nil }
    }

    func codeChanged() { looks = [:] }

    // how the code moves it, and what goes along
    private func look(_ part: String) async -> Engine.Answer<MoveAnswer> {
        if let asked = looks[part] { return await asked.value }
        let task = Task { [writing, weak workspace] () -> Engine.Answer<MoveAnswer> in
            await writing?.value
            guard let engine = workspace?.engine else { return .problem("The builder isn't running") }
            if engine.report?.focus != nil { return .problem("Wait until the other parts are built, then try again") }
            return await engine.ask("/move", ["part": part])
        }
        looks[part] = task
        return await task.value
    }

    // MARK: - taking a part

    // its arrows
    func click(_ hit: Hit?, adding: Bool, twice: Bool) {
        guard isOn, drag == nil else { return }
        turn += 1
        chosen = hit?.part
        tell(Self.idle)
        guard let part = chosen else { return }
        let mine = turn
        Task {
            if let problem = await look(part).refused, mine == turn { (chosen, drag) = (nil, nil); tell(problem, bad: true) }
        }
    }

    // the pointer goes down on a part, and will slide it along that side, unless that is seen from too flat
    func take(_ hit: Hit?, at start: CGPoint, freely: Bool) -> Bool {
        guard isOn else { return false }
        if drag != nil { return true }  // let go of, but not written yet
        guard let hit, let workspace, let eye = workspace.names.eye, let mesh = workspace.mesh(of: hit.part), mesh.positions.count >= 3 * hit.triangle + 3 else { return false }
        let corners = mesh.positions[3 * hit.triangle..<3 * hit.triangle + 3].map(P.init), out = simd_cross(corners[1] - corners[0], corners[2] - corners[0])
        let origin = hit.point + offset(hit.part), seen = simd_normalize(eye.at - origin)
        func largest(_ v: P) -> Int { (1..<3).reduce(0) { abs(v[$1]) > abs(v[$0]) ? $1 : $0 } }
        let plane = abs(seen[largest(out)]) < 0.25 ? largest(seen) : largest(out)
        return begin(hit.part, axis: nil, plane: plane, origin: origin, at: start)
    }

    private func begin(_ part: String, axis: Int?, plane: Int, origin: P, at start: CGPoint) -> Bool {
        guard let from = point(start, axis, plane, origin) else { return false }
        turn += 1
        drag = Drag(part: part, axis: axis, plane: plane, origin: origin, from: from, start: start)
        if part != chosen { tell(Self.idle) }
        chosen = part
        let mine = turn
        Task {
            let answer = await look(part)
            guard mine == turn, drag != nil else { return }
            guard case .done(let done) = answer, let look = done.look, look.at.count == 3 else {
                (drag, chosen) = (nil, nil)
                return tell(answer.refused ?? "It can't be moved", bad: true)
            }
            drag?.look = look
            drag?.stops = stops(drag!.parts)
            if let last = drag?.last { pull(to: last.at, freely: last.freely) }
            if drag?.ended == true { letGo() }
        }
        return true
    }

    private func offset(_ part: String) -> P { workspace?.offsets[part].map(P.init) ?? P() }

    private func stops(_ parts: [String]) -> PartStops? {
        guard let workspace, let report = workspace.engine?.report else { return nil }
        let all = (report.parts + report.references).compactMap { part -> PartStops.Part? in
            guard let mesh = workspace.mesh(of: part.name) else { return nil }
            let known = known[part.name] ?? PartStops.Part(part.name, corners: mesh.positions)
            self.known[part.name] = known
            return known.moved(offset(part.name))
        }
        return PartStops(moving: all.filter { parts.contains($0.name) }, rest: all.filter { !parts.contains($0.name) })
    }

    // where the pointer is on the arrow's line, or on the plane it slides in
    private func point(_ at: CGPoint, _ axis: Int?, _ plane: Int, _ origin: P) -> P? {
        guard let eye = workspace?.names.eye else { return nil }
        let ray = eye.ray(at)
        if let axis {
            var way = P()
            way[axis] = 1
            return 1 - ray[axis] * ray[axis] < 1e-3 ? nil : origin + way * SizeNames.along(at, origin, way, eye)  // nil: looking along it
        }
        let far = (origin[plane] - eye.at[plane]) / ray[plane]
        return far.isFinite && far > 0 ? eye.at + ray * far : nil
    }

    // MARK: - dragging

    // held by an arrow at one point of the view, and pulled to another
    func drag(from start: CGPoint, to end: CGPoint, freely: Bool) {
        if drag == nil {
            guard let chosen, let arrow = drawn?.arrows.first(where: { $0.grip.contains(start) }), begin(chosen, axis: arrow.axis, plane: arrow.axis, origin: arrow.at, at: start) else { return }
        }
        pull(to: end, freely: freely)
    }

    func pull(to end: CGPoint, freely: Bool) {
        guard var drag, !drag.ended || drag.look != nil else { return }
        drag.last = (end, freely)
        defer { self.drag = drag }
        guard let look = drag.look, let stops = drag.stops, drag.moves || hypot(end.x - drag.start.x, end.y - drag.start.y) >= 4, let eye = workspace?.names.eye else { return }
        drag.moves = true
        guard let at = point(end, drag.axis, drag.plane, drag.origin) else { return }
        (drag.by, drag.met) = stops.settle(at - drag.from, now: P(look.at[0], look.at[1], look.at[2]), by: drag.by, axes: drag.axes, pixel: eye.pixel(drag.origin), freely: freely)
        var said: [String] = []
        for text in drag.met.map(\.text) where !said.contains(text) { said.append(text) }
        tell("\(partLabel(drag.part)): \(([PartStops.words(drag.by)] + said).joined(separator: ", "))")
    }

    func letGo() { letGo(keep: true) }
    private func letGo(keep: Bool) {
        guard let was = drag else { return }
        if keep, was.look == nil { drag?.ended = true; return }  // as soon as it is known how the code moves it
        turn += 1
        drag = nil
        guard keep, was.moves, was.by != P(), let workspace else { return tell(Self.idle) }
        let mine = turn
        looks = [:]
        // the part stays there meanwhile
        let id = workspace.shift(was.parts, by: was.by)
        writing = Task {
            let problem = await workspace.move(was.part, by: was.by, id)
            guard isOn, mine == turn else { return }
            tell(problem ?? "Moved \(partLabel(was.part)) in the code. ⌘Z puts it back", bad: problem != nil)
        }
    }

    // how far the parts are that are held now
    var shift: (parts: [String], by: P)? { drag.flatMap { $0.moves ? ($0.parts, $0.by) : nil } }

    // MARK: - on the screen

    // the camera is somewhere else
    func looked() { if chosen != nil { objectWillChange.send() } }

    struct Arrow { let axis: Int, at: P, shaft, head, grip: Path }
    struct Drawn { let arrows: [Arrow], frames: Path }
    var drawn: Drawn? {
        guard isOn, let chosen, let workspace, let eye = workspace.names.eye else { return nil }
        let offsets = workspace.offsets
        let boxes = (drag?.parts ?? [chosen]).compactMap { name in
            workspace.engine?.meshes[name]?.box.map { PartStops.Box(low: P($0.low), high: P($0.high)).moved(offsets[name].map(P.init) ?? P()) }
        }
        guard let box = PartStops.Box.all(boxes) else { return nil }
        let arrows = (0..<3).compactMap { axis -> Arrow? in
            if let drag, drag.moves, drag.axis.map({ $0 != axis }) ?? (drag.plane == axis) { return nil }
            var at = box.middle, way = P()
            (at[axis], way[axis]) = (box.high[axis], 1)
            let pixel = eye.pixel(at), side = simd_cross(way, at - eye.at), long = simd_length(side), wide = long > 1e-9 ? side / long * pixel : P()
            func point(_ out: Double, _ aside: Double = 0) -> CGPoint { eye.screen(at + way * out * pixel + wide * aside) }
            return Arrow(axis: axis, at: at,
                         shaft: Path { $0.addLines([point(6), point(42)]) },
                         head: Path { $0.addLines([point(58), point(42, 6), point(42, -6)]); $0.closeSubpath() },
                         grip: Path { $0.addLines([point(2, 10), point(60, 10), point(60, -10), point(2, -10)]); $0.closeSubpath() })
        }
        let frames = Path { path in
            guard let drag, let mine = drag.stops?.box.moved(drag.by) else { return }
            for stop in drag.met { path.addLines(stop.frame(mine).map(eye.screen)); path.closeSubpath() }
        }
        return Drawn(arrows: arrows, frames: frames)
    }
}

private extension Engine.Answer {
    var refused: String? { if case .problem(let text) = self { text } else { nil } }
}

// the arrows of the part, to drag, and frames where it meets another one. The parts themselves are dragged on the model
struct MoveOverlay: View {
    @ObservedObject var tool: MoveTool
    let offsets: [String: SIMD3<Float>]  // it is drawn again when a part was moved
    private static let colors = [0xe5484d, 0x30a46c, 0x3e8ed0].map { Theme.color($0, $0) }

    var body: some View {
        if let drawn = tool.drawn {
            ZStack {
                drawn.frames.stroke(Theme.color(0xf97316, 0xf97316), lineWidth: 1.5)
                ForEach(drawn.arrows, id: \.axis) { arrow in
                    arrow.shaft.stroke(Self.colors[arrow.axis], style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                    arrow.head.fill(Self.colors[arrow.axis])
                }
            }
            .allowsHitTesting(false)
            Rectangle().fill(.clear)
                .contentShape(Path { path in drawn.arrows.forEach { path.addPath($0.grip) } })
                .onContinuousHover(coordinateSpace: .named(NamesOverlay.space)) { hover in
                    if case .active(let at) = hover, drawn.arrows.contains(where: { $0.grip.contains(at) }) { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
                }
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(NamesOverlay.space))
                    .onChanged { if $0.translation != .zero { tool.drag(from: $0.startLocation, to: $0.location, freely: NSEvent.modifierFlags.contains(.option)) } }
                    .onEnded { _ in tool.letGo() })
        }
    }
}

// what it does, along the bottom of the model while the tool is on
struct MoveBar: View {
    @ObservedObject var tool: MoveTool

    var body: some View {
        if tool.isOn {
            HStack(spacing: 10) {
                Text(tool.text).font(Theme.small).foregroundStyle(tool.isBad ? Theme.bad : Theme.text).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Done") { tool.stop() }.buttonStyle(WebButton()).fixedSize().help("Esc")
            }
            .frame(maxWidth: 440)
            .panel()
        }
    }
}
