import AppKit
import simd
import StudioCore
import SwiftUI

// Measuring on the model, as in the browser's measure.js: a click takes a corner, an edge or a face, and a second one shows how far
// the two are apart. StudioCore's MeasuredPart and Measured work it out, for the parts as they are put together, also while they are
// shown apart. The numbers follow the model when a size changes, and nothing is written in the code
@MainActor
final class MeasureTool: ObservableObject, PointTool {
    typealias P = SIMD3<Double>

    @Published private(set) var isOn = false
    @Published private(set) var picked: [MeasuredPart.Taken] = []  // one or two
    @Published private(set) var over: MeasuredPart.Taken?
    @Published private(set) var said: Measured?
    @Published private(set) var isLost = false  // what was picked isn't in the model any more
    private(set) var shown: String?
    let looks = true
    private(set) var marks: [EdgeTool.Marks] = []
    private weak var workspace: Workspace?
    private var known: [String: MeasuredPart] = [:], count = 0

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    // MARK: - on and off

    func toggle() { isOn ? stop() : start() }

    private func start() {
        guard let workspace, workspace.engine?.report != nil else { return }
        (isOn, known) = (true, [:])  // parts may have been moved
        workspace.took(self)
    }

    func stop() {
        guard isOn else { return }
        (isOn, over, known) = (false, nil, [:])
        measure([])
    }

    func pressed(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if isOn, event.keyCode == 53 { stop(); return true }
        guard !event.modifierFlags.contains(.shift), event.charactersIgnoringModifiers?.lowercased() == "i",
              !(event.window?.firstResponder is NSText), workspace?.naming == nil, workspace?.engine?.report != nil else { return false }
        toggle()
        return true
    }

    func modelChanged() {
        guard let id = workspace?.modelId, id != shown else { return }
        let was = known
        (shown, known) = (id, [:])
        guard isOn else { return }
        over = nil
        let now = picked.compactMap { old in was[old.part].flatMap { part(old.part)?.again(old, was: $0) } }
        let lost = now.count < picked.count
        measure(lost ? [] : now)
        isLost = lost
    }

    // MARK: - the parts

    private func part(_ name: String) -> MeasuredPart? {
        if let part = known[name] { return part }
        guard let workspace, let mesh = workspace.mesh(of: name), let faces = workspace.edges.faces(of: name) else { return nil }
        let part = MeasuredPart(name, faces, lines: mesh.edges.sharp + mesh.edges.smooth, moved: workspace.moves[name].map(P.init) ?? P())
        known[name] = part
        return part
    }

    // from where it is put together to where it is drawn, with the parts apart
    private func apart(_ name: String) -> P { (workspace?.offsets[name].map(P.init) ?? P()) - (workspace?.moves[name].map(P.init) ?? P()) }

    // the model for the sizes as they are now isn't there yet
    var isLate: Bool { workspace.map { $0.sketch != nil && $0.instant && $0.steps.shown == nil } ?? false }
    var isApart: Bool { picked.count == 2 && simd_distance(apart(picked[0].part), apart(picked[1].part)) > 1e-3 }

    // MARK: - the pointer

    func point(_ at: CGPoint?, _ hit: Hit?, freely: Bool) {
        guard isOn else { return }
        let next = at.flatMap { pick($0, hit, freely) }
        guard next != over else { return }
        over = next
        mark()
    }

    func click(_ at: CGPoint, _ hit: Hit?, freely: Bool) {
        guard isOn, !isLate else { return }
        over = nil
        guard let found = pick(at, hit, freely) else { return measure([]) }
        measure(picked.contains(found) ? picked.filter { $0 != found } : picked.count == 1 ? picked + [found] : [found])
    }

    private func pick(_ at: CGPoint, _ hit: Hit?, _ freely: Bool) -> MeasuredPart.Taken? {
        guard let workspace, let report = workspace.engine?.report, let eye = workspace.names.eye, !isLate else { return nil }
        if freely { return hit.flatMap { part($0.part)?.free($0.point) } }
        let hidden = workspace.hiddenParts
        let shown = (report.parts + report.references).filter { !hidden.contains($0.name) }.compactMap { part($0.name) }.map { (part: $0, by: apart($0.name)) }
        return MeasuredPart.pick(at, shown, screen: eye.place, sees: workspace.names.sees) ?? hit.flatMap { part($0.part)?.face($0.triangle) }
    }

    private func measure(_ taken: [MeasuredPart.Taken]) {
        (picked, isLost) = (taken, false)
        said = taken.count == 2 ? Measured(taken[0], taken[1]) : taken.first.map { Measured($0) }
        mark()
    }

    // MARK: - what is drawn

    // edges and faces on the parts: one mark for each picked, then the one under the pointer
    private func mark() {
        func made(_ taken: MeasuredPart.Taken?) -> EdgeTool.Marks {
            count += 1
            guard let taken, let mesh = workspace?.mesh(of: taken.part), let part = part(taken.part) else { return .init(id: count) }
            switch taken.place {
            case .corner, .free: return .init(id: count)
            case .edge(let n): return .init(id: count, part: taken.part, lines: [(mesh.edges.sharp + mesh.edges.smooth)[n]])
            case .face(let first): return .init(id: count, part: taken.part, corners: part.triangles(first).flatMap { mesh.positions[3 * $0..<3 * $0 + 3] })
            }
        }
        marks = isOn ? [made(picked.first), made(picked.count > 1 ? picked[1] : nil), made(over.flatMap { picked.contains($0) ? nil : $0 })] : []
    }

    // the camera is somewhere else
    func looked() { if isOn, said != nil || over != nil { objectWillChange.send() } }

    struct Drawn { var line: [CGPoint] = [], beyond: [[CGPoint]] = [], dots: [CGPoint] = [], over: CGPoint?, label: (text: String, at: CGPoint, long: Double)? }
    var drawn: Drawn? {
        guard isOn, !isLate, let eye = workspace?.names.eye else { return nil }
        func screen(_ part: String, _ at: P) -> CGPoint? {
            let p = eye.place(at + apart(part))
            return p.z > 0 ? CGPoint(x: p.x, y: p.y) : nil
        }
        var drawn = Drawn()
        if let over, over.shape.kind == .point { drawn.over = screen(over.part, over.shape.middle) }
        guard let said else { return drawn }
        let ends = said.ends.compactMap { screen($0.part, $0.at) }
        guard ends.count == said.ends.count, let a = ends.first, let b = ends.last else { return drawn }
        if ends.count == 2 { drawn.line = ends }
        drawn.beyond = zip(ends, said.beyond).compactMap { end, to in to.flatMap { screen($0.part, $0.at) }.map { [end, $0] } }
        if said.dots { drawn.dots = ends }
        drawn.label = (said.text, CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), hypot(a.x - b.x, a.y - b.y))
        return drawn
    }
}

extension Eye {
    // x and y in the view, and how far from the eye
    func place(_ p: SIMD3<Double>) -> SIMD3<Double> {
        let v = matrix * SIMD4(p, 1)
        return SIMD3((v.x / v.w + 1) / 2 * size.width, (1 - v.y / v.w) / 2 * size.height, v.w)
    }
}

// the line between the two, its ends and its number, over the model
struct MeasureOverlay: View {
    @ObservedObject var tool: MeasureTool
    let offsets: [String: SIMD3<Float>], isLate: Bool  // it is drawn again when they change
    private static let color = Theme.color(0xea580c, 0xea580c)

    var body: some View {
        if let drawn = tool.drawn {
            Canvas { context, _ in
                func path(_ points: [CGPoint]) -> Path { Path { $0.addLines(points) } }
                func dot(_ at: CGPoint, _ radius: Double, _ color: Color) {
                    let circle = Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: 2 * radius, height: 2 * radius))
                    context.fill(circle, with: .color(color))
                    context.stroke(circle, with: .color(.white), lineWidth: 1.5)
                }
                if let over = drawn.over { dot(over, 5, Theme.color(0xfb923c, 0xfb923c)) }
                for line in drawn.beyond { context.stroke(path(line), with: .color(Self.color), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [3, 4])) }
                context.stroke(path(drawn.line), with: .color(Theme.bg), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                context.stroke(path(drawn.line), with: .color(Self.color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                drawn.dots.forEach { dot($0, 4, Self.color) }
                guard let label = drawn.label else { return }
                let text = context.resolve(Text(label.text).font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundColor(Theme.text)), size = text.measure(in: CGSize(width: 400, height: 40))
                let at = CGPoint(x: label.at.x, y: label.at.y - (label.long > size.width + 48 ? 0 : 24))  // beside a line too short for it
                let box = Path(roundedRect: CGRect(x: at.x - size.width / 2 - 9, y: at.y - size.height / 2 - 3, width: size.width + 18, height: size.height + 6), cornerRadius: 6)
                context.fill(box, with: .color(Theme.bg))
                context.stroke(box, with: .color(Self.color), lineWidth: 1)
                context.draw(text, at: at)
            }
            .allowsHitTesting(false)
        }
    }
}

// the number and the others that go with it, along the bottom of the model while the tool is on
struct MeasureBar: View {
    @ObservedObject var tool: MeasureTool
    let isLate: Bool

    var body: some View {
        if tool.isOn {
            HStack(spacing: 14) {
                Group {
                    if let said = tool.said {
                        VStack(alignment: .leading, spacing: 4) {
                            (Text(said.what.isEmpty ? "" : said.what + "  ").font(Theme.small) + Text(said.text).font(.system(size: 14, weight: .semibold).monospacedDigit())).textSelection(.enabled)
                            if !said.rows.isEmpty || tool.isApart {
                                HStack(spacing: 14) {
                                    ForEach(Array(said.rows.enumerated()), id: \.offset) { _, row in
                                        HStack(spacing: 5) {
                                            if !row.name.isEmpty { Text(row.name).foregroundStyle(Theme.dim) }
                                            Text(row.value).monospacedDigit()
                                        }
                                    }
                                    if tool.isApart { Text("with the parts together").foregroundStyle(Theme.dim) }
                                }
                                .font(Theme.small)
                            }
                        }
                    } else {
                        Text(tool.isLost ? "The model changed, click what to measure again" : "Click a corner, an edge or a face. Hold ⌥ for any point on a surface")
                            .font(Theme.small).foregroundStyle(tool.isLost ? Theme.bad : Theme.text)
                    }
                }
                .fixedSize().opacity(isLate ? 0.45 : 1)
                Spacer(minLength: 0)
                Button("Done") { tool.stop() }.buttonStyle(WebButton()).fixedSize().help("Esc")
            }
            .frame(minWidth: 440).fixedSize()
            .panel()
        }
    }
}

struct MeasureButton: View {
    @ObservedObject var tool: MeasureTool

    var body: some View {
        Button { tool.toggle() } label: { Label("Measure", systemImage: "ruler") }.buttonStyle(WebButton(primary: tool.isOn)).help("Measure (I)")
    }
}
