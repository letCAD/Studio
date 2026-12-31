import AppKit
import StudioCore
import SwiftUI

// Holes and cutouts made on the model, as in the browser's hole.js: a click on a surface places one, a drag moves it, and Cut
// writes it in the code of its part. Until the model is built with it, only its outline is drawn
@MainActor
final class HoleTool: ObservableObject, ModelTool {
    typealias Hole = HoleEdit.Hole
    enum Deep: String, CaseIterable { case wall = "Through this wall", all = "Through everything", mm = "To a depth" }

    struct Spot { let part, owner: String; let look: HoleEdit.Look; var place: HolePlace }

    @Published private(set) var isOn = false
    @Published private(set) var text = ""
    @Published private(set) var isBad = false
    @Published private(set) var spot: Spot?
    @Published private(set) var ready = false  // it can be moved and cut
    @Published var kind = Hole.Kind.circle
    @Published var width = 5.0
    @Published var height = 3.0
    @Published var screw = 3.0
    @Published var upright = false
    @Published var from = Hole.Origin.center
    @Published var deep = Deep.wall
    @Published var depth = 3.0
    @Published var named = UserDefaults.standard.object(forKey: "bevel.variable") as? Bool ?? true { didSet { UserDefaults.standard.set(named, forKey: "bevel.variable") } }

    private weak var workspace: Workspace?
    private var axes: [String: PartAxes] = [:], turn = 0, busy = false
    private(set) var shown: String?
    private var grabbed: (x: Double, y: Double)?  // where in the hole it is held

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    // MARK: - on and off

    func toggle() { isOn ? stop() : start() }

    private func start() {
        guard !busy, workspace?.engine?.report != nil else { return }
        isOn = true
        clear()
        workspace?.took(self)
    }

    func stop() {
        guard isOn else { return }
        isOn = false
        clear()
    }

    func pressed(_ event: NSEvent) -> Bool {
        guard isOn, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if event.keyCode == 53 { stop(); return true }
        guard event.keyCode == 36 || event.keyCode == 76, ready, !(event.window?.firstResponder is NSText), workspace?.naming == nil else { return false }
        Task { await cut() }
        return true
    }

    func modelChanged() {
        guard let id = workspace?.engine?.report?.id, id != shown else { return }
        (shown, axes) = (id, [:])
        if spot != nil { clear(ready ? "The model changed, click the surface again" : nil) }
    }

    private func tell(_ text: String, bad: Bool = false) { (self.text, isBad) = (text, bad) }

    private func clear(_ text: String? = nil, bad: Bool = false) {
        turn += 1
        (spot, ready, grabbed) = (nil, false, nil)
        tell(text ?? "Click the surface to cut, then drag the hole into place", bad: bad)
    }

    // MARK: - placing it

    func click(_ hit: Hit?, adding: Bool, twice: Bool) {
        guard isOn, !busy else { return }
        guard let hit, let workspace, let faces = workspace.edges.faces(of: hit.part) else { return clear() }
        let name = partLabel(hit.part)
        guard let (owner, also) = workspace.owner(of: hit.part) else { return clear("\(name) isn't made by a struct of its own, cut it in the code", bad: true) }
        turn += 1
        let mine = turn
        ready = false
        tell("Finding the side…")
        Task {
            do {
                let look = try await look(owner), axes = look.turns ? try await axes(of: hit.part, faces, mirrors: look.mirrors) : .model
                guard mine == turn else { return }
                let place = try HolePlace(faces, at: hit.point, triangle: hit.triangle, axes: axes, name: name)
                // a connector is put in by its height from the bottom, which stays when the part gets taller
                if spot?.part != hit.part || spot?.place.side != place.side { from = kind == .usbc && ![.top, .bottom].contains(place.side) ? .bottom : .center }
                spot = Spot(part: hit.part, owner: owner, look: look, place: place)
                move(to: (place.x, place.y), near: hit.reach)
                ready = true
                tell("On the \(place.side.rawValue) of \(name), drag it into place\(also)")
            } catch {
                if mine == turn { clear("\(error)", bad: true) }
            }
        }
    }

    private struct Asked: Encodable { let owner: String; var hole: Hole? }

    private func look(_ owner: String) async throws -> HoleEdit.Look {
        let answer: Engine.Answer<HoleEdit.Look>? = await workspace?.engine?.ask("/hole", Asked(owner: owner))
        guard case .done(let look) = answer else { throw ConfigError(answer?.problem ?? "The builder isn't running") }
        return look
    }

    // which way a part stands that its code turned
    private func axes(of part: String, _ faces: PartFaces, mirrors: Bool) async throws -> PartAxes {
        if let known = axes[part] { return known }
        let id = shown
        let found = try await PartAxes.find(faces, mirrors: mirrors) { points in
            switch await workspace?.rule(for: part, points, reach: 0.001, "side", to: "cut") {
            case .answer(let answer)?: return answer.rule ?? ""
            case .problem(let problem)?: throw ConfigError(problem)
            case nil: throw ConfigError("The builder isn't running")
            }
        }
        guard let found else { throw ConfigError("\(partLabel(part)) is turned on the model in a way Studio can't follow, cut it in the code") }
        if id == shown { axes[part] = found }
        return found
    }

    private func move(to at: (x: Double, y: Double), near: Double) { spot?.place.move(at.x, at.y, near: near, from: from) }

    // x and y as they are written, from where they are measured
    var x: Double {
        get { spot.map { tidy($0.place.x - $0.place.origin(from).x) } ?? 0 }
        set { if let place = spot?.place { spot?.place.put(x: tidy(newValue + place.origin(from).x), y: place.y) } }
    }
    var y: Double {
        get { spot.map { tidy($0.place.y - $0.place.origin(from).y) } ?? 0 }
        set { if let place = spot?.place { spot?.place.put(x: place.x, y: tidy(newValue + place.origin(from).y)) } }
    }
    private func tidy(_ value: Double) -> Double { (value * 1000).rounded() / 1000 + 0 }  // no -0

    // MARK: - its shape

    var hole: Hole {
        var hole = Hole(kind, on: spot?.place.side ?? .top, width: width)
        switch kind {
        case .circle: hole.variable = named
        case .screw: (hole.width, hole.screw) = (Hole.screws.first { $0.size == screw }!.clearance, screw)
        case .usbc: (hole.width, hole.height, hole.upright) = (Hole.port.width, Hole.port.height, upright)
        case .slot: (hole.height, hole.upright) = (height, upright)
        case .rectangle: hole.height = height
        }
        (hole.from, hole.x, hole.y) = (from, x, y)
        return hole
    }

    // MARK: - on the screen

    // the camera is somewhere else
    func looked() { if spot != nil { objectWillChange.send() } }

    private var offset: SIMD3<Double> { spot.flatMap { workspace?.offsets[$0.part] }.map(SIMD3<Double>.init) ?? SIMD3() }

    struct Drawn { let outline: Path, middles: Path, grip: Path }
    var drawn: Drawn? {
        guard isOn, let spot, let eye = workspace?.names.eye else { return nil }
        let place = spot.place, offset = offset
        func at(_ x: Double, _ y: Double) -> CGPoint { eye.screen(place.point(x, y, place.near) + offset) }
        let round = hole.outline.map { at(place.x + $0.x, place.y + $0.y) }
        let outline = Path { if !round.isEmpty { $0.addLines(round); $0.closeSubpath() } }
        // the middle of the side, where the hole is on it
        let middles = Path { path in
            let far = place.origin(.right).x, top = place.origin(.top).y
            if place.x == 0 { path.addLines([at(0, -top), at(0, top)]) }
            if place.y == 0 { path.addLines([at(-far, 0), at(far, 0)]) }
        }
        // a small one can be held by a few pixels round it
        let size = hole.outline.reduce(SIMD2(repeating: 8 * eye.pixel(place.point(place.x, place.y, place.near) + offset))) { pointwiseMax($0, $1) }
        let grip = Path { $0.addLines([(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { at(place.x + $0 * size.x, place.y + $1 * size.y) }); $0.closeSubpath() }
        return Drawn(outline: outline, middles: middles, grip: grip)
    }

    // held at one point of the view, and pulled to another
    func drag(from start: CGPoint, to end: CGPoint) {
        guard ready, let place = spot?.place else { return }
        if grabbed == nil, let at = under(start) { grabbed = (at.x - place.x, at.y - place.y) }
        if let grabbed, let at = under(end) { move(to: (at.x - grabbed.x, at.y - grabbed.y), near: at.near / 2) }
    }
    func letGo() { grabbed = nil }

    // a point of the view on the plane of the surface, from the middle of the side. near: a few pixels there, in mm
    private func under(_ point: CGPoint) -> (x: Double, y: Double, near: Double)? {
        guard let place = spot?.place, let eye = workspace?.names.eye else { return nil }
        let way = eye.ray(point), start = eye.at - offset, towards = (way * place.out).sum()
        guard towards < 0 else { return nil }
        let far = ((place.point(0, 0, place.near) - start) * place.out).sum() / towards
        guard far > 0 else { return nil }
        let at = place.across(start + way * far)
        return (at.x, at.y, 8 * eye.pixel(eye.at + way * far))
    }

    // MARK: - writing it

    func cut() async {
        guard ready, !busy, let spot, let workspace else { return }
        var hole = hole
        guard hole.width > 0, hole.height ?? 1 > 0 else { return tell("Give a size above 0 mm", bad: true) }
        if kind == .slot, width <= height { return tell("A slot is longer than it is wide, tick Upright to turn it", bad: true) }
        guard let depth = spot.place.depth(deep == .wall ? .wall : deep == .all ? .all : .mm(depth), of: hole, spot.look) else { return tell("Give a depth above 0 mm", bad: true) }
        hole.depth = depth
        (busy, ready) = (true, false)
        let mine = turn, problem = await workspace.write(Asked(owner: spot.owner, hole: hole), to: "/hole")
        busy = false
        guard mine == turn else { return }
        ready = problem != nil
        problem.map { tell($0, bad: true) } ?? tell("Click the surface to cut, then drag the hole into place")  // its outline stays until the model has it
    }
}

// the hole over the model, to drag. Anywhere else the mouse goes through to the model
struct HoleOverlay: View {
    @ObservedObject var tool: HoleTool
    let offsets: [String: SIMD3<Float>]  // it is drawn again when the model is exploded

    var body: some View {
        if let drawn = tool.drawn {
            ZStack {
                drawn.outline.fill(Theme.color(0x18181b, 0x18181b).opacity(0.85))
                drawn.middles.stroke(Theme.color(0xfdba74, 0xfdba74), lineWidth: 1)
                drawn.outline.stroke(Theme.color(0xf97316, 0xf97316), lineWidth: 1.5)
            }
            .allowsHitTesting(false)
            Color.clear
                .contentShape(drawn.grip)
                .onContinuousHover(coordinateSpace: .named(NamesOverlay.space)) { hover in
                    if case .active(let at) = hover, tool.ready, drawn.grip.contains(at) { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
                }
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(NamesOverlay.space))
                    .onChanged { if $0.translation != .zero { tool.drag(from: $0.startLocation, to: $0.location) } }
                    .onEnded { _ in tool.letGo() })
        }
    }
}

// what is cut, where and how deep: along the bottom of the model while the tool is on
struct HoleBar: View {
    @ObservedObject var tool: HoleTool

    var body: some View {
        if tool.isOn {
            VStack(alignment: .leading, spacing: 10) {
                Text(tool.text).font(Theme.small).foregroundStyle(tool.isBad ? Theme.bad : Theme.text).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    choice("Shape", $tool.kind, [(.circle, "Round hole"), (.screw, "Screw hole"), (.usbc, "USB-C"), (.slot, "Slot"), (.rectangle, "Rectangle")])
                    if tool.kind == .screw { choice("Screw", $tool.screw, HoleEdit.Hole.screws.map { ($0.size, "M\(numberText($0.size))") }) }
                    if tool.kind == .circle { label("Ø") }
                    if [.circle, .slot, .rectangle].contains(tool.kind) { number("Width in mm", $tool.width) }
                    if [.slot, .rectangle].contains(tool.kind) { label("×"); number("Height in mm", $tool.height) }
                    if [.slot, .usbc].contains(tool.kind) { Toggle("Upright", isOn: $tool.upright).toggleStyle(.checkbox).font(Theme.small).help("Turned a quarter") }
                    if tool.kind == .circle {
                        Toggle("Variable", isOn: $tool.named).toggleStyle(.checkbox).font(Theme.small)
                            .help("Gives the size a name and a slider, such as var hole = 5. Without it the number is written in the cut")
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    Group {
                        label("x"); number("x", $tool.x)
                        label("y"); number("y", $tool.y)
                    }
                    .disabled(!tool.ready)
                    label("from")
                    choice("Measured from", $tool.from, [(.center, "centre"), (.bottom, "bottom"), (.top, "top"), (.left, "left"), (.right, "right")])
                        .help("Where x and y are measured from: the place that stays when the part changes size")
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    choice("Depth", $tool.deep, HoleTool.Deep.allCases.map { ($0, $0.rawValue) })
                    if tool.deep == .mm { number("Depth in mm", $tool.depth); label("mm") }
                    Spacer(minLength: 0)
                    Button("Cancel") { tool.stop() }.buttonStyle(WebButton()).fixedSize().help("Esc")
                    Button("Cut", action: cut).buttonStyle(WebButton(primary: true)).fixedSize().help("Return")
                        .disabled(!tool.ready).opacity(tool.ready ? 1 : 0.5)
                }
            }
            .frame(width: 440)
            .panel()
        }
    }

    private func cut() { Task { await tool.cut() } }
    private func label(_ text: String) -> some View { Text(text).font(Theme.small).foregroundStyle(Theme.label) }
    private func number(_ name: String, _ value: Binding<Double>) -> some View {
        TextField("", value: value, format: .number.precision(.fractionLength(0...3)))
            .textFieldStyle(.roundedBorder).frame(width: 58).onSubmit(cut).accessibilityLabel(name)
    }
    private func choice<T: Hashable>(_ name: String, _ value: Binding<T>, _ all: [(T, String)]) -> some View {
        Picker(name, selection: value) { ForEach(all, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize()
    }
}
