import AppKit
import simd
import StudioCore
import SwiftUI

// A sketch drawn on a flat face, then extruded, as in the browser's sketch.js: a click takes the face, the camera turns to it, and
// StudioCore's SketchPen draws there. Extrude shows it standing on the face or cut into it, and Add or Cut writes it in the code
@MainActor
final class SketchTool: ObservableObject, HoldTool {
    typealias P = SIMD3<Double>
    typealias Q = SIMD2<Double>
    typealias Way = SketchEdit.Drawing.Way
    typealias Key = SketchShape.Dimension.Key

    struct Spot { let part, owner, also: String; let look: HoleEdit.Look, axes: PartAxes; var face: SketchFace }

    @Published private(set) var isOn = false
    @Published private(set) var spot: Spot?
    @Published private(set) var pen = SketchPen()
    @Published private(set) var isRaised = false  // drawn, and how far it goes is asked
    @Published private(set) var busy = false
    @Published private(set) var entry: (key: Key, text: String)?  // a dimension that is typed
    @Published private var said: (text: String, isBad: Bool)?
    @Published var way = Way.add
    @Published var size = 5.0
    @Published var through = false
    @Published var named = UserDefaults.standard.object(forKey: "bevel.variable") as? Bool ?? true { didSet { UserDefaults.standard.set(named, forKey: "bevel.variable") } }

    let whole: String? = "Sketch"
    private(set) var shown: String?
    private weak var workspace: Workspace?
    private var turn = 0
    private enum Drag { case pen(began: Bool, from: CGPoint, to: CGPoint), shape, arrow(off: Double) }
    private var drag: Drag?

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    var text: String { said?.text ?? pen.problem ?? (isRaised ? "Pull the arrow, or type how far. Into the part it cuts" : pen.hint + (pen.isEmpty ? spot?.also ?? "" : "")) }
    var isBad: Bool { said?.isBad ?? (pen.problem != nil) }

    // MARK: - on and off

    func toggle() { isOn ? stop() : start() }

    private func start() {
        guard !busy, workspace?.engine?.report != nil else { return }
        isOn = true
        clear()
        workspace?.took(self)
    }

    func stop() {
        guard isOn, !busy else { return }
        isOn = false
        clear()
    }

    private func clear(_ text: String? = nil) {
        turn += 1
        (spot, pen, isRaised, entry, drag, way, through) = (nil, SketchPen(), false, nil, nil, .add, false)
        tell(text ?? "Click the flat face to draw on", bad: text != nil)
    }

    private func tell(_ text: String, bad: Bool = false) { said = (text, bad) }

    private func change(_ change: (inout SketchPen) -> Void) {
        said = nil
        change(&pen)
        if let key = entry?.key, !pen.dimensions.contains(where: { $0.key == key }) { entry = nil }
    }

    // the sketch stays when its face is still there
    func modelChanged() {
        guard let id = workspace?.modelId, id != shown else { return }
        shown = id
        guard isOn, !busy, let was = spot else { return }
        guard let faces = workspace?.edges.faces(of: was.part), let triangle = PulledFace.triangle(of: faces, at: was.face.point, out: was.face.out),
              let face = try? SketchFace(faces, at: was.face.point, triangle: triangle, axes: was.axes) else { return clear("The model changed, click the face again") }
        spot?.face = face
        pen.snaps = face.snaps
        if face.add == nil { way = .cut }
    }

    // MARK: - the face

    private struct Asked: Encodable { let owner: String; var drawing: SketchEdit.Drawing? }

    func click(_ hit: Hit?, adding: Bool, twice: Bool) {
        guard isOn, !busy else { return }
        if spot != nil { return isRaised ? () : change { $0.deselect() } }
        guard let hit, let workspace, let faces = workspace.edges.faces(of: hit.part) else { return clear() }
        let name = partLabel(hit.part)
        guard let (owner, also) = workspace.owner(of: hit.part) else { return clear("\(name) isn't made by a struct of its own, draw it in the code") }
        turn += 1
        let mine = turn
        tell("Finding the face…")
        Task {
            do {
                let answer: Engine.Answer<HoleEdit.Look>? = await workspace.engine?.ask("/hole", Asked(owner: owner))
                guard case .done(let look) = answer else { throw ConfigError(answer?.problem ?? "The builder isn't running") }
                guard let axes = look.turns ? try await workspace.axes(of: hit.part, faces, mirrors: look.mirrors, to: "draw on") : .model else {
                    throw ConfigError("\(name) is turned on the model in a way Studio can't follow, draw it in the code")
                }
                guard mine == turn, isOn else { return }
                let face = try SketchFace(faces, at: hit.point, triangle: hit.triangle, axes: axes)
                (spot, said) = (Spot(part: hit.part, owner: owner, also: also, look: look, axes: axes, face: face), nil)
                pen.snaps = face.snaps
                way = face.add == nil ? .cut : .add
                see()
            } catch {
                if mine == turn { tell("\(error)", bad: true) }
            }
        }
    }

    // straight at the face with its own up to the top, or from aside to see how far it goes. A little from below, so that there is an up at all
    private func see() {
        guard let face = spot?.face else { return }
        let isLevel = abs(face.out.z) > 0.9
        func lean(_ by: Double) -> P { isLevel ? face.up * (face.out.z > 0 ? -by : by) : P() }
        let direction = face.out + (isRaised ? face.right * 0.7 + (isLevel ? lean(0.8) : P(0, 0, 0.6)) : lean(0.05))
        // and as much below it as the bar covers
        let wide = face.high - face.low, more = 0.3 * max(wide.y, 0.6 * wide.x, 5)
        let around = [Q(face.low.x, face.low.y - more), Q(face.high.x, face.low.y - more), Q(face.low.x, face.high.y), face.high].map { face.solid($0) + offset }
        workspace?.lookFrom([direction.x, direction.y, direction.z], up: isLevel && !isRaised ? face.up : nil,
                            at: .init(low: around.reduce(around[0], pointwiseMin), high: around.reduce(around[0], pointwiseMax)))
    }

    private var offset: P { spot.flatMap { workspace?.offsets[$0.part] }.map(P.init) ?? P() }

    // MARK: - the pointer

    // a point of the view on the face. near: a few pixels there, in mm
    private func under(_ point: CGPoint) -> (at: Q, near: Double)? {
        guard let face = spot?.face, let eye = workspace?.names.eye else { return nil }
        let ray = eye.ray(point), towards = simd_dot(ray, face.out), start = eye.at - offset, far = simd_dot(face.origin - start, face.out) / towards
        guard abs(towards) > 0.02, far > 0 else { return nil }
        return (face.flatten(start + ray * far), 9 * eye.pixel(eye.at + ray * far))
    }

    func holds(_ at: CGPoint) -> Bool {
        guard isOn, spot != nil else { return false }
        if busy { return true }
        if isRaised { return raised?.grip.contains(at) == true }
        return pen.tool != .select || under(at).flatMap { pen.touched($0.at, near: $0.near) } != nil
    }

    func take(_ hit: Hit?, at: CGPoint, freely: Bool) -> Bool {
        guard holds(at) else { return false }
        guard !busy else { return true }
        if isRaised { drag = along(at).map { .arrow(off: $0 - far) }; return true }
        guard let (point, near) = under(at) else { return false }
        if entry != nil, !pen.isDrafting { enter() }
        guard pen.tool != .select else {
            drag = .shape
            change { _ = $0.hold(point, near: near) }
            return true
        }
        drag = .pen(began: !pen.isDrafting, from: at, to: at)
        change { pen in
            let began = !pen.isDrafting
            pen.point(point, near: near, freely: freely)
            if began { pen.put() }
        }
        return true
    }

    func pull(to: CGPoint, freely: Bool) {
        switch drag {
        case .arrow(let off): raise(to, off)
        case .shape: if let (at, near) = under(to) { change { $0.pull(at, near: near, freely: freely) } }
        case .pen(let began, let from, _):
            drag = .pen(began: began, from: from, to: to)
            point(to, freely: freely)
        case nil: break
        }
    }

    // a second point: a click, or the end of a drag from the first
    func letGo() {
        switch drag {
        case .pen(let began, let from, let to): if !began || hypot(to.x - from.x, to.y - from.y) > 5 { change { $0.put() }; entry = nil }
        case .shape: change { $0.letGo() }
        case .arrow, nil: break
        }
        drag = nil
    }

    func point(_ at: CGPoint?, freely: Bool) {
        guard isOn, spot != nil, !busy, !isRaised, pen.tool != .select else { return }
        guard let at, let (point, near) = under(at) else { return pen.leave() }
        pen.point(point, near: near, freely: freely)
        NSCursor.crosshair.set()
    }

    // MARK: - keys

    private static let keys: [String: SketchPen.Tool] = ["l": .line, "a": .arc, "r": .rectangle, "c": .circle, "v": .select]

    func pressed(_ event: NSEvent) -> Bool {
        guard !(event.window?.firstResponder is NSText), workspace?.naming == nil else { return false }
        let letter = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.modifierFlags.contains(.command) {
            guard isOn, spot != nil, !isRaised, !busy, letter == "z", event.modifierFlags.isDisjoint(with: [.shift, .control, .option]) else { return false }
            entry = nil
            change { $0.undo() }
            return true
        }
        guard event.modifierFlags.isDisjoint(with: [.control, .option]) else { return false }
        guard isOn, spot != nil, !busy else {
            guard !busy, letter == "s" && !event.modifierFlags.contains(.shift) || isOn && event.keyCode == 53, workspace?.engine?.report != nil else { return false }
            toggle()
            return true
        }
        switch event.keyCode {
        case 53: escape()
        case 36, 76: entry != nil ? enter() : go()
        case 48 where entry != nil: next(back: event.modifierFlags.contains(.shift))
        case 51, 117:
            if let entry { type(entry.key, String(entry.text.dropLast())) }
            else if !isRaised { change { $0.isDrafting ? $0.undo() : $0.remove() } }
        default:
            guard let one = letter.first, letter.count == 1 else { return false }
            if one.isNumber || ".,-".contains(one) {
                if !isRaised, let key = entry?.key ?? pen.dimensions.first?.key { type(key, (entry?.text ?? "") + letter) }
            } else if one.isLetter {
                if !isRaised, let tool = Self.keys[letter] { choose(tool) }
            } else { return false }
        }
        return true
    }

    private func escape() {
        let wasTyping = entry != nil
        entry = nil
        if isRaised { return back() }
        if wasTyping, !pen.isDrafting { return }
        said = nil
        if !pen.escape() { pen.isEmpty ? stop() : tell("Cancel drops the sketch") }
    }

    func choose(_ tool: SketchPen.Tool) {
        entry = nil
        change { $0.choose(tool) }
    }

    func remove() { change { $0.remove() } }
    func place(_ at: Q) { change { $0.place(at) } }

    // MARK: - dimensions that are typed

    private func read(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }

    func type(_ key: Key, _ text: String) {
        entry = (key, text)
        change { $0.type(key, read(text)) }
    }

    private func enter() {
        guard let (key, text) = entry else { return }
        entry = nil
        change { pen in
            if pen.isDrafting { pen.put() } else if !text.isEmpty { pen.size(key, read(text)) }
        }
    }

    private func next(back: Bool) {
        guard let was = entry else { return }
        if !pen.isDrafting { enter() }
        let keys = pen.dimensions.map(\.key)
        guard let i = keys.firstIndex(of: was.key) else { return }
        entry = (keys[(i + (back ? keys.count - 1 : 1)) % keys.count], "")
    }

    // MARK: - extruded

    var isThrough: Bool { way == .cut && through }
    private var far: Double { way == .add ? size : -(isThrough ? spot?.face.deep ?? 0 : size) }

    func back() {
        isRaised = false
        said = nil
        see()
    }

    // on to how far, then into the code
    func go() {
        guard let spot, !busy else { return }
        entry = nil
        guard isRaised else {
            change { $0.close() }
            guard !pen.isDrafting, !pen.isEmpty else { return }
            isRaised = true
            return see()
        }
        guard isThrough || size > 0 else { return tell("Give a \(way == .add ? "height" : "depth") above 0 mm", bad: true) }
        guard let place = way == .add ? spot.face.add : spot.face.cut, let workspace else { return }
        busy = true
        let drawing = SketchEdit.Drawing(way, on: place, size: isThrough ? nil : size, hollows: spot.look.hollows, variable: named, SketchShape.nested(pen.shapes).map { $0.shape.written(holes: $0.holes) })
        Task {
            let problem = await workspace.write(Asked(owner: spot.owner, drawing: drawing), to: "/draw", in: spot.owner)
            busy = false
            if let problem { tell(problem, bad: true) } else { stop() }
        }
    }

    // where its arrow stands on the face
    private var foot: Q {
        guard let first = SketchShape.nested(pen.shapes).first?.shape else { return Q() }
        guard case .outline = first else { return first.place }
        return first.points.reduce(Q(), +) / Double(first.points.count)
    }

    // how far out of the face the pointer is, along the arrow
    private func along(_ p: CGPoint) -> Double? {
        guard let face = spot?.face, let eye = workspace?.names.eye else { return nil }
        let start = face.solid(foot) + offset
        guard 1 - pow(simd_dot(face.out, eye.ray(p)), 2) > 1e-3 else { return nil }
        return SizeNames.along(p, start, face.out, eye)
    }

    private func raise(_ p: CGPoint, _ off: Double) {
        guard let face = spot?.face, let eye = workspace?.names.eye, let at = along(p) else { return }
        let step = [0.1, 0.5, 1, 5].first { $0 >= 2 * eye.pixel(face.solid(foot, far) + offset) } ?? 10
        var to = ((((at - off) / step).rounded() * step) * 1000).rounded() / 1000
        if face.add == nil, to > 0 { to = -step }
        guard to != 0 else { return }
        said = nil
        (way, through, size) = (to > 0 ? .add : .cut, false, abs(to))
    }

    // MARK: - on the screen

    // the camera is somewhere else
    func looked() { if spot != nil { objectWillChange.send() } }

    struct Drawn { let board, grid, middle, shapes, chosen, line, guides, dots: Path }
    var drawn: Drawn? {
        guard isOn, !isRaised, let face = spot?.face, let eye = workspace?.names.eye else { return nil }
        let offset = offset
        func at(_ q: Q) -> CGPoint { eye.screen(face.solid(q) + offset) }
        func lines(_ all: [(Q, Q)]) -> Path { Path { path in for (a, b) in all { path.move(to: at(a)); path.addLine(to: at(b)) } } }
        func round(_ shapes: [SketchShape]) -> Path { Path { path in for s in shapes { path.addLines(s.points.map(at)); path.closeSubpath() } } }
        let (low, high) = (face.low, face.high), step = [1, 2, 5, 10, 20, 50, 100].first { max(high.x - low.x, high.y - low.y) / $0 <= 40 } ?? 200.0
        func marks(_ from: Double, _ to: Double) -> [Double] { Array(stride(from: (from / step).rounded(.up) * step, through: to, by: step)) }
        return Drawn(board: Path { path in
                         for i in stride(from: 0, to: face.corners.count - 2, by: 3) { path.addLines(face.corners[i..<i + 3].map { eye.screen($0 + offset) }); path.closeSubpath() }
                     },
                     grid: lines(marks(low.x, high.x).map { (Q($0, low.y), Q($0, high.y)) } + marks(low.y, high.y).map { (Q(low.x, $0), Q(high.x, $0)) }),
                     middle: lines([(Q(min(low.x, 0), 0), Q(max(high.x, 0), 0)), (Q(0, min(low.y, 0)), Q(0, max(high.y, 0)))]),
                     shapes: round(pen.shapes.indices.filter { $0 != pen.selected }.map { pen.shapes[$0] }), chosen: round(pen.chosen.map { [$0] } ?? []),
                     line: Path { $0.addLines(pen.line.map(at)) }, guides: lines(pen.guides.map { ($0.from, $0.to) }),
                     dots: Path { path in for p in pen.dots.map(at) { path.addEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)) } })
    }

    // beside what they measure, so that it can still be clicked
    struct Label: Identifiable { let id: Key, name, text: String, at: CGPoint, isTyped, isOpen: Bool }
    var labels: [Label] {
        guard isOn, !isRaised, let face = spot?.face, let eye = workspace?.names.eye else { return [] }
        return pen.dimensions.map { d in
            let isOpen = entry?.key == d.key, text = d.sign + (isOpen && entry?.text.isEmpty == false ? entry!.text : numberText((d.value * 1000).rounded() / 1000)) + d.unit
            let at = eye.screen(face.solid(d.at) + offset), away = eye.screen(face.solid(d.away) + offset), long = max(hypot(at.x - away.x, at.y - away.y), 1e-6)
            let half = CGFloat(text.count) * 3.6 + 8
            return Label(id: d.key, name: d.name, text: text, at: CGPoint(x: at.x + (at.x - away.x) / long * (12 + half), y: at.y + (at.y - away.y) / long * 21), isTyped: pen.isTyped(d.key), isOpen: isOpen)
        }
    }

    struct Raised { let body, rims, shaft, head, grip: Path }
    var raised: Raised? {
        guard isOn, isRaised, far != 0, let face = spot?.face, let eye = workspace?.names.eye else { return nil }
        let offset = offset, far = far
        func at(_ q: Q, _ out: Double) -> CGPoint { eye.screen(face.solid(q, out) + offset) }
        var body = Path(), rims = Path()
        for s in pen.shapes {
            let low = s.points.map { at($0, 0) }, high = s.points.map { at($0, far) }
            for ring in [low, high] { rims.addLines(ring); rims.closeSubpath() }
            // the walls, each the same way round, so that together they are one shade
            for i in low.indices {
                let j = (i + 1) % low.count, wall = [low[i], low[j], high[j], high[i]]
                body.addLines(wall.indices.reduce(0) { $0 + wall[$1].x * wall[($1 + 1) % 4].y - wall[($1 + 1) % 4].x * wall[$1].y } < 0 ? wall : wall.reversed())
                body.closeSubpath()
            }
        }
        let start = face.solid(foot, far) + offset, out = far > 0 ? face.out : -face.out, pixel = eye.pixel(start), side = simd_cross(out, start - eye.at), long = simd_length(side)
        let wide = long > 1e-9 ? side / long * pixel : P()
        func point(_ out0: Double, _ aside: Double = 0) -> CGPoint { eye.screen(start + out * out0 * pixel + wide * aside) }
        return Raised(body: body, rims: rims, shaft: Path { $0.addLines([point(0), point(24)]) }, head: Path { $0.addLines([point(38), point(24, 6), point(24, -6)]); $0.closeSubpath() },
                      grip: Path { $0.addLines([point(-6, 11), point(44, 11), point(44, -11), point(-6, -11)]); $0.closeSubpath() })
    }
    // the end of it, with its holes
    var lid: Path {
        guard isRaised, let face = spot?.face, let eye = workspace?.names.eye else { return Path() }
        return Path { path in for s in pen.shapes { path.addLines(s.points.map { eye.screen(face.solid($0, far) + offset) }); path.closeSubpath() } }
    }
}

// the sketch over the model. The mouse goes through it, to the view that gives it to the tool, but for the sizes to click
struct SketchOverlay: View {
    @ObservedObject var tool: SketchTool
    let offsets: [String: SIMD3<Float>]  // it is drawn again when the model is exploded
    private let orange = Theme.color(0xf97316, 0xf97316), blue = Theme.color(0x2563eb, 0x2563eb)

    var body: some View {
        if let drawn = tool.drawn {
            ZStack {
                drawn.board.fill(.white.opacity(0.45))
                drawn.grid.stroke(Theme.color(0x71717a, 0x71717a).opacity(0.18), lineWidth: 1)
                drawn.middle.stroke(orange.opacity(0.55), lineWidth: 1)
                drawn.guides.stroke(orange.opacity(0.7), lineWidth: 1)
                drawn.shapes.stroke(blue, lineWidth: 2.5)
                drawn.chosen.stroke(orange, lineWidth: 3)
                drawn.line.stroke(orange, lineWidth: 3)
                drawn.dots.fill(orange)
            }
            .allowsHitTesting(false)
            ForEach(tool.labels) { label in
                Text(label.text).font(.system(size: 12).monospacedDigit()).fixedSize()
                    .foregroundStyle(label.isOpen || label.isTyped ? orange : Theme.text)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Theme.bg, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(label.isOpen ? orange : Theme.line, lineWidth: label.isOpen ? 1.5 : 1))
                    .onTapGesture { tool.type(label.id, "") }
                    .help("\(label.name): click it, or type a number")
                    .accessibilityLabel("\(label.name) \(label.text)").accessibilityAddTraits(.isButton)
                    .position(label.at)
            }
            .allowsHitTesting(!tool.pen.isDrafting)
        }
        if let raised = tool.raised {
            let color = tool.way == .add ? orange : Theme.color(0x18181b, 0x18181b)
            ZStack {
                raised.body.fill(color.opacity(tool.way == .add ? 0.3 : 0.4))
                tool.lid.fill(color.opacity(tool.way == .add ? 0.3 : 0.4), style: FillStyle(eoFill: true))
                raised.rims.stroke(orange, lineWidth: 2)
                raised.shaft.stroke(orange, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                raised.head.fill(orange)
            }
            .allowsHitTesting(false)
        }
    }
}

// what to draw with, then how far it goes: along the bottom of the model while the tool is on
struct SketchBar: View {
    @ObservedObject var tool: SketchTool
    @FocusState private var isSizing: Bool

    private static let pens: [(SketchPen.Tool, String, WebIcon)] = [
        (.select, "Select (V)", WebIcon(shapes: #"<path d="M4 2.5 12.5 8 8.6 9 6.6 12.8z"/>"#)),
        (.line, "Line (L)", WebIcon(shapes: #"<path d="M3.5 12.5 12.5 3.5"/><circle cx="3" cy="13" r="1.3"/><circle cx="13" cy="3" r="1.3"/>"#)),
        (.arc, "Arc (A)", WebIcon(shapes: #"<path d="M3 11.7A8.7 8.7 0 0 1 11.7 3"/><circle cx="3" cy="13" r="1.3"/><circle cx="13" cy="3" r="1.3"/>"#)),
        (.rectangle, "Rectangle (R)", WebIcon(shapes: #"<path d="M2.5 4h11v8h-11z"/>"#)),
        (.circle, "Circle (C)", WebIcon(shapes: #"<circle cx="8" cy="8" r="5.5"/><circle cx="8" cy="8" r=".6"/>"#)),
    ]

    var body: some View {
        if tool.isOn {
            VStack(alignment: .leading, spacing: 10) {
                Text(tool.text).font(Theme.small).foregroundStyle(tool.isBad ? Theme.bad : Theme.text).fixedSize(horizontal: false, vertical: true)
                if tool.spot != nil {
                    HStack(spacing: 10) {
                        if tool.isRaised { far } else { pens }
                        Spacer(minLength: 0)
                    }
                }
                HStack(spacing: 10) {
                    if tool.isRaised {
                        Toggle("Variables", isOn: $tool.named).toggleStyle(.checkbox).font(Theme.small)
                            .help("Gives the sizes names and sliders, such as var bossHeight = 5. Without it the numbers are written in the call")
                    }
                    Spacer(minLength: 0)
                    Button("Cancel") { tool.stop() }.buttonStyle(WebButton()).fixedSize()
                    if tool.isRaised { Button("Back") { tool.back() }.buttonStyle(WebButton()).fixedSize().help("Esc") }
                    if tool.spot != nil {
                        let ready = !tool.busy && (tool.isRaised || !tool.pen.isEmpty || tool.pen.canClose)
                        Button(!tool.isRaised ? "Extrude…" : tool.way == .add ? "Add" : "Cut") { tool.go() }
                            .buttonStyle(WebButton(primary: true)).fixedSize().help("Return").disabled(!ready).opacity(ready ? 1 : 0.5)
                    }
                }
            }
            .disabled(tool.busy)
            .frame(maxWidth: 440)
            .panel()
            .onChange(of: tool.isRaised) { isSizing = $0 }
        }
    }

    @ViewBuilder private var pens: some View {
        HStack(spacing: 2) {
            ForEach(Self.pens, id: \.0) { pen, name, icon in
                Button { tool.choose(pen) } label: {
                    icon.frame(width: 38, height: 28)
                        .foregroundStyle(tool.pen.tool == pen ? Theme.text : Theme.dim)
                        .background(tool.pen.tool == pen ? Theme.bg : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(name).accessibilityLabel(name)
            }
        }
        .padding(2).background(Theme.muted, in: RoundedRectangle(cornerRadius: 7))
        if !tool.pen.isDrafting, let place = tool.pen.chosen?.place {
            Group {
                number("x", place.x) { tool.place(.init($0, place.y)) }
                number("y", place.y) { tool.place(.init(place.x, $0)) }
            }
            .help("From the middle of the face: the middle of the shape, or where an outline starts")
            Button("Delete") { tool.remove() }.buttonStyle(WebButton()).fixedSize().help("⌫")
        }
    }

    @ViewBuilder private var far: some View {
        Picker("Add or cut", selection: $tool.way) {
            if tool.spot?.face.add != nil { Text("Add").tag(SketchTool.Way.add) }
            Text("Cut").tag(SketchTool.Way.cut)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        if !tool.isThrough {
            TextField("", value: $tool.size, format: .number.precision(.fractionLength(0...3)))
                .textFieldStyle(.roundedBorder).frame(width: 64).focused($isSizing).onSubmit(tool.go).accessibilityLabel("How far in mm")
            Text("mm").font(Theme.small).foregroundStyle(Theme.label)
        }
        if tool.way == .cut { Toggle("Through all", isOn: $tool.through).toggleStyle(.checkbox).font(Theme.small) }
    }

    private func number(_ name: String, _ value: Double, _ set: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 5) {
            Text(name).font(Theme.small).foregroundStyle(Theme.label)
            TextField("", value: Binding { value } set: { set($0) }, format: .number.precision(.fractionLength(0...3)))
                .textFieldStyle(.roundedBorder).frame(width: 58).accessibilityLabel(name)
        }
    }
}
