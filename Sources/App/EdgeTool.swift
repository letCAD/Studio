import AppKit
import StudioCore
import SwiftUI

// Chamfers, roundings and hollows made on the model, as in the browser's edge-tools.js: clicks take edges, or the faces that a
// hollow leaves open, and Apply writes the call in the code of their part. The server finds the rule that takes them
@MainActor
final class EdgeTool: ObservableObject {
    typealias P = SIMD3<Double>

    enum Kind: String, CaseIterable {
        case chamfer, fillet, hollow
        var title: String { switch self { case .chamfer: "Chamfer"; case .fillet: "Round"; case .hollow: "Hollow" } }
        var key: String { switch self { case .chamfer: "c"; case .fillet: "f"; case .hollow: "h" } }
        var byFace: Bool { self == .hollow }
    }

    // drawn on a part: lines, or triangles
    struct Marks: Equatable {
        var id = 0  // another one for each change
        var part: String?
        var lines: [[Float]] = [], corners: [SIMD3<Float>] = []
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }

    @Published private(set) var kind: Kind?  // what Apply writes, while the tool is on
    @Published private(set) var text = ""
    @Published private(set) var isBad = false
    @Published private(set) var part: String?  // the one that something is selected of
    @Published private(set) var busy = false
    @Published private(set) var selected = Marks()
    @Published private(set) var hovered = Marks()
    @Published var size = 1.0
    @Published var named = UserDefaults.standard.object(forKey: "bevel.variable") as? Bool ?? true { didSet { UserDefaults.standard.set(named, forKey: "bevel.variable") } }

    private weak var workspace: Workspace?
    private var sizes: [Kind: Double] = [.chamfer: 1, .fillet: 2, .hollow: 2]
    private var edges: Set<Int> = [], open: [PartFaces.Side] = [], all = false  // all: the whole part, or no side open
    private var rule: String?, turn = 0, finding: Task<Void, Never>?
    private var faces: [String: PartFaces] = [:], words: [String: String] = [:], over: String?, marks = 0, shown: String?

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    // MARK: - on and off

    func start(_ to: Kind?) {
        guard !busy || to == nil else { return }
        let keeps = kind?.byFace == false && to?.byFace == false  // between chamfer and round, what is selected stays
        kind = to
        if let to { size = sizes[to]! }
        guard !keeps else { return }
        clear()
        hover(nil)
        guard to != nil, let workspace else { return }
        workspace.clearPick()
        workspace.selected = nil
    }

    func toggle(_ to: Kind) { start(kind == to ? nil : to) }

    // C, F and H, Return and Escape. True when it was for this
    func pressed(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if event.keyCode == 53, kind != nil { start(nil); return true }
        guard !(event.window?.firstResponder is NSText), workspace?.naming == nil else { return false }
        if event.keyCode == 36 || event.keyCode == 76, kind != nil, part != nil { Task { await apply() }; return true }
        guard !event.modifierFlags.contains(.shift), workspace?.engine?.report != nil, let to = Kind.allCases.first(where: { $0.key == event.charactersIgnoringModifiers?.lowercased() }) else { return false }
        toggle(to)
        return true
    }

    // another model is shown: its lines are others
    func modelChanged() {
        guard let id = workspace?.engine?.report?.id, id != shown else { return }
        (shown, faces, words, over) = (id, [:], [:], nil)
        hovered = mark()
        if kind != nil, part != nil { clear("The model changed, click the \(kind!.byFace ? "faces" : "edges") again") }
    }

    private func tell(_ text: String, bad: Bool = false) { (self.text, isBad) = (text, bad) }

    private func clear(_ text: String? = nil, bad: Bool = false) {
        turn += 1
        (part, edges, open, all, rule) = (nil, [], [], false, nil)
        selected = mark()
        tell(text ?? (kind?.byFace == true ? "Click the face to leave open, ⇧-click for more" : "Click an edge or a face, ⇧-click for more, double-click for the whole part"), bad: bad)
    }

    // MARK: - clicks

    // triangle: of the part's mesh; reach: how far from a line a click still means it
    struct Hit { let part: String; let point: P; let triangle: Int; let reach: Double }

    func click(_ hit: Hit?, adding: Bool, twice: Bool = false) {
        guard let kind, !busy else { return }
        guard let hit, let faces = faces(of: hit.part) else { return adding ? () : clear() }
        if kind.byFace { return clickFace(hit, faces, adding) }
        if twice { return select(hit.part, [], whole: true) }
        let numbers = faces.lines(at: hit.point, triangle: hit.triangle, reach: hit.reach)
        guard !numbers.isEmpty else { return tell("There is no sharp edge there", bad: true) }
        guard adding, let part else { return select(hit.part, numbers) }
        guard hit.part == part else { return tell("One part at a time: apply this one first", bad: true) }
        if all { return select(part, numbers) }
        let next = numbers.isSubset(of: edges) ? edges.subtracting(numbers) : edges.union(numbers)
        next.isEmpty ? clear() : select(part, next)
    }

    private func clickFace(_ hit: Hit, _ faces: PartFaces, _ adding: Bool) {
        guard let side = faces.side(hit.triangle) else { return tell("Only a flat face on the outside of the part can be left open", bad: true) }
        guard adding, let part else { return openUp(hit.part, [side]) }
        guard hit.part == part else { return tell("One part at a time: apply this one first", bad: true) }
        let next = open.contains { $0.key == side.key } ? open.filter { $0.key != side.key } : open + [side]
        next.isEmpty ? clear() : openUp(part, next)
    }

    // the whole part, or a hollow with no side open
    func whole() {
        guard let kind, let workspace, let report = workspace.engine?.report else { return }
        let shown = (report.parts + report.references).map(\.name).filter { !workspace.hiddenParts.contains($0) }
        guard let part = part ?? (shown.count == 1 ? shown[0] : nil) else { return tell(kind.byFace ? "Click the part first" : "Click the part first, or double-click it", bad: true) }
        kind.byFace ? openUp(part, []) : select(part, [], whole: true)
    }

    func hover(_ hit: Hit?) {
        guard let kind, !busy, let hit, let faces = faces(of: hit.part) else {
            if over != nil { (over, hovered) = (nil, mark()) }
            return
        }
        let side = kind.byFace ? faces.side(hit.triangle) : nil
        let lines = kind.byFace ? [] : faces.lines(at: hit.point, triangle: hit.triangle, reach: hit.reach)
        let new = side.map { "\(hit.part) side \($0.key)" } ?? (lines.isEmpty ? nil : "\(hit.part) \(lines.sorted())")
        guard new != over else { return }
        over = new
        hovered = new == nil ? mark() : mark(hit.part, lines: lines, sides: side.map { [$0] } ?? [])
    }

    // MARK: - what is selected

    private func known(_ part: String) -> Report.Part? { workspace?.engine?.report.flatMap { ($0.parts + $0.references).first { $0.name == part } } }

    // what to say of the others it is written for; nil when there is no code of its own to write it in
    private func take(_ part: String) -> String? {
        guard let owner = known(part)?.owner, !owner.isEmpty else {
            clear("\(partLabel(part)) isn't made by a struct of its own, \(verb) it in the code", bad: true)
            return nil
        }
        turn += 1
        (self.part, rule) = (part, nil)
        let all = (workspace?.engine?.report).map { $0.parts + $0.references } ?? [], count = all.filter { $0.owner == owner }.count
        return count > 1 ? ". All \(count) parts made by \(owner) get it" : ""
    }

    private var verb: String { kind == .fillet ? "round" : kind?.rawValue ?? "change" }

    private func select(_ part: String, _ numbers: Set<Int>, whole: Bool = false) {
        guard let also = take(part), let faces = faces(of: part) else { return }
        (edges, open, all) = (numbers, [], whole)
        selected = mark(part, lines: whole ? Set(faces.lines.indices) : numbers)
        if whole { return tell("The whole \(partLabel(part))\(also)") }
        tell("Finding the edges…")
        let mine = turn
        finding = Task {
            let found = await ask(part, numbers.sorted().map(faces.middle), reach: 0.1)
            guard mine == turn else { return }
            switch found {
            case .problem(let problem): clear(problem, bad: true)
            case .answer(let answer):
                rule = answer.rule
                let count = answer.count ?? 0, stable = answer.stable ?? true
                tell("\(count) edge\(count == 1 ? "" : "s"): \(answer.rule ?? "")\(also)\(stable ? "" : ". By position, so it won’t follow when sizes change")", bad: !stable)
            }
        }
    }

    private func openUp(_ part: String, _ sides: [PartFaces.Side]) {
        guard let also = take(part), let faces = faces(of: part) else { return }
        (edges, open, all) = ([], sides, sides.isEmpty)
        selected = mark(part, lines: all ? Set(faces.lines.indices) : [], sides: sides)
        if all { return tell("\(partLabel(part)), closed all round: the room inside won't show unless you cut the view\(also)") }
        tell("Finding the side…")
        let mine = turn, before = finding
        finding = Task {
            await before?.value  // one after the other: the server drops a question for the next one
            for side in sides where words["\(part) \(side.key)"] == nil {
                guard mine == turn else { return }
                let found = await ask(part, side.points, reach: 0.001)
                guard mine == turn else { return }
                switch found {
                case .problem(let problem): return clear(problem, bad: true)
                case .answer(let answer):
                    guard let rule = answer.rule, PartFaces.open([rule]) != nil else {
                        return clear("That face can't be left open: it has to be the top, bottom, front, back, left or right of the part as its code makes it", bad: true)
                    }
                    words["\(part) \(side.key)"] = rule
                }
            }
            guard mine == turn else { return }
            rule = PartFaces.open(sides.compactMap { words["\(part) \($0.key)"] })
            tell("Open: \((rule ?? "").filter { !".[]".contains($0) })\(also)")
        }
    }

    private enum Found { case answer(Engine.PickAnswer), problem(String) }

    // the rule for those points of the part as it is made
    private func ask(_ part: String, _ points: [P], reach: Double) async -> Found {
        guard let workspace, let engine = workspace.engine, let owner = known(part)?.owner else { return .problem("The builder isn't running") }
        let pick = Engine.PickRequest.Pick(file: "code2cad-\(owner)", line: 1, part: part, points: points.map { [$0.x, $0.y, $0.z] }, reach: reach)
        switch await engine.pick(.init(values: workspace.values, pick: pick)) {
        case .offline: return .problem("The builder isn't running")
        case .busy: return .problem("Wait for the code to compile, then click again")
        case .failed: return .problem("The \(kind?.byFace == true ? "side" : "edges") could not be found")
        case .answer(let answer):
            guard let error = answer.error else { return .answer(answer) }
            return .problem(error.contains("code2cad-") ? "The body of \(owner) isn't one solid with its modifiers, \(verb) it in the code" : error)
        }
    }

    // MARK: - writing it

    struct Asked: Encodable { let owner, step: String; let size: Double; let rule: String?; let limit: Double?; let variable: Bool }

    func apply() async {
        guard !busy, let kind, let part, let workspace, let owner = known(part)?.owner else { return }
        guard size > 0 else { return tell("Give a size above 0 mm", bad: true) }
        let limit = kind.byFace ? faces(of: part)?.thickest(open: open) : nil
        if let limit, size >= limit - 1e-6 { return tell("Too thick: the walls would meet, keep it under \(numberText((limit * 100).rounded(.down) / 100)) mm", bad: true) }
        busy = true
        defer { busy = false }
        let mine = turn
        await finding?.value
        guard mine == turn, all || rule != nil else { return }
        sizes[kind] = size
        let problem = await workspace.write(Asked(owner: owner, step: kind.rawValue, size: size, rule: all ? nil : rule, limit: limit, variable: named), to: "/bevel")
        guard self.kind == kind else { return }
        if let problem { tell(problem, bad: true) } else { clear() }
    }

    // MARK: - what is drawn

    private func faces(of part: String) -> PartFaces? {
        if let known = faces[part] { return known }
        guard let mesh = workspace?.engine?.meshes[part] else { return nil }
        let made = PartFaces(corners: mesh.positions, sharp: mesh.edges.sharp, smooth: mesh.edges.smooth)
        faces[part] = made
        return made
    }

    private func mark(_ part: String? = nil, lines: Set<Int> = [], sides: [PartFaces.Side] = []) -> Marks {
        marks += 1
        guard let part, let mesh = workspace?.engine?.meshes[part] else { return Marks(id: marks) }
        return Marks(id: marks, part: part, lines: lines.sorted().map { mesh.edges.sharp[$0] },
                     corners: sides.flatMap(\.triangles).flatMap { mesh.positions[3 * $0..<3 * $0 + 3] })
    }
}

// what is selected, how large, and Apply: along the bottom of the model while the tool is on
struct EdgeBar: View {
    @ObservedObject var tool: EdgeTool

    var body: some View {
        if let kind = tool.kind {
            VStack(alignment: .leading, spacing: 10) {
                Text(tool.text).font(Theme.small).foregroundStyle(tool.isBad ? Theme.bad : Theme.text).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(kind.byFace ? "Closed inside" : "Whole part") { tool.whole() }.buttonStyle(WebButton()).fixedSize()
                        .help(kind.byFace ? "No open side: the room inside can only be seen by cutting the view, and a printer may need to put supports in it" : "Or double-click the part")
                    Text(kind.byFace ? "Wall" : "Size").font(Theme.small).foregroundStyle(Theme.label)
                    TextField("", value: $tool.size, format: .number.precision(.fractionLength(0...3)))
                        .textFieldStyle(.roundedBorder).frame(width: 58).onSubmit(apply)
                        .accessibilityLabel(kind.byFace ? "Wall thickness in mm" : "Size in mm")
                    Text("mm").font(Theme.small).foregroundStyle(Theme.dim)
                    Toggle("Variable", isOn: $tool.named).toggleStyle(.checkbox).font(Theme.small)
                        .help("Gives the size a name and a slider, such as var chamfer = 1. Without it the number is written in the call")
                    Spacer(minLength: 0)
                    Button("Cancel") { tool.start(nil) }.buttonStyle(WebButton()).fixedSize().help("Esc")
                    Button(kind.title, action: apply).buttonStyle(WebButton(primary: true)).fixedSize().help("Return")
                        .disabled(tool.part == nil || tool.busy).opacity(tool.part == nil || tool.busy ? 0.5 : 1)
                }
            }
            .frame(width: 500)
            .panel()
        }
    }

    private func apply() { Task { await tool.apply() } }
}

// the tools that change the shape, among the others
struct ShapeButtons: View {
    @ObservedObject var tool: EdgeTool

    var body: some View {
        HStack(spacing: 6) {
            Text("Shape").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.label)
            Spacer()
            ForEach(EdgeTool.Kind.allCases, id: \.self) { kind in
                let on = tool.kind == kind
                Button { tool.toggle(kind) } label: {
                    HStack(spacing: 5) {
                        ShapeIcon(kind: kind).frame(width: 14, height: 14)
                        Text(kind.title).font(Theme.small)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .foregroundStyle(on ? Theme.accent : Theme.dim)
                    .background(on ? Theme.accentSoft : Theme.muted, in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(kind.title) (\(kind.key.uppercased()))")
            }
        }
    }
}

// as the browser's: a square with a corner cut or rounded off, or its inside gone
private struct ShapeIcon: View {
    let kind: EdgeTool.Kind

    var body: some View {
        GeometryReader { g in
            Path { path in
                switch kind {
                case .chamfer: path.addLines([(2, 14), (2, 2), (8.5, 2), (14, 7.5), (14, 14)].map { CGPoint(x: $0.0, y: $0.1) })
                case .fillet:
                    path.addLines([CGPoint(x: 2, y: 14), CGPoint(x: 2, y: 2), CGPoint(x: 7, y: 2)])
                    path.addArc(center: CGPoint(x: 7, y: 9), radius: 7, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
                    path.addLine(to: CGPoint(x: 14, y: 14))
                case .hollow: path.addLines([(2, 2), (2, 14), (14, 14), (14, 2), (11, 2), (11, 11), (5, 11), (5, 2)].map { CGPoint(x: $0.0, y: $0.1) })
                }
                path.closeSubpath()
            }
            .applying(CGAffineTransform(scaleX: g.size.width / 16, y: g.size.height / 16))
            .stroke(lineWidth: 1.2)
        }
    }
}
