import AppKit
import simd
import StudioCore
import SwiftUI

// A pattern of a part, from its menu, as in the browser's copy.js: the copies are drawn on the model until they are written in the
// assembly, as `Post().at(Pattern.corners(50, 30))`
@MainActor
final class RepeatTool: ObservableObject, ModelTool {
    // the copies as they are drawn
    struct Copies: Equatable { let part: String, color: Int, places: [PartPattern.Place] }

    @Published private(set) var isOn = false
    @Published private(set) var problem: String?
    @Published private(set) var busy = false
    @Published private(set) var part = ""
    @Published var pattern: PartPattern? { didSet { if pattern != oldValue { problem = nil } } }
    private(set) var shown: String?
    let whole: String? = "Repeat"
    private weak var workspace: Workspace?
    private var turn = 0, own: PartStops.Box?

    var text: String { problem ?? pattern?.problem ?? "Repeat \(partLabel(part))" }
    var isBad: Bool { (problem ?? pattern?.problem) != nil }
    var isReady: Bool { !busy && pattern != nil && pattern?.problem == nil }

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    func open(_ part: String) {
        stop()
        turn += 1
        let mine = turn
        Task {
            guard let workspace, let engine = workspace.engine else { return }
            let answer: Engine.Answer<CopyAnswer> = await engine.ask("/copy", CopyAsked(part: part, way: .look))
            guard mine == turn, let report = engine.report else { return }
            guard case .done(let done) = answer, let look = done.look else { return workspace.say("\(partLabel(part)) can't be repeated. \(answer.problem ?? "")", good: false) }
            guard let own = box(part) else { return }
            let rest = (report.parts + report.references).map(\.name).filter { $0 != part }.compactMap(box)
            (self.part, self.own, pattern, problem, isOn) = (part, own, PartPattern(own, rest: .all(rest), look: look), nil, true)
            workspace.took(self)
            workspace.exploder.together()
        }
    }

    private func box(_ name: String) -> PartStops.Box? {
        guard let workspace, let box = workspace.engine?.meshes[name]?.box else { return nil }
        let offset = workspace.offsets[name] ?? .zero
        return .init(low: .init(box.low + offset), high: .init(box.high + offset))
    }

    func stop() {
        guard !busy else { return }
        turn += 1
        if isOn { (isOn, pattern, problem) = (false, nil, nil) }
    }

    func click(_ hit: Hit?, adding: Bool, twice: Bool) {}

    func pressed(_ event: NSEvent) -> Bool {
        guard isOn, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        if event.keyCode == 53 { stop(); return true }
        guard event.keyCode == 36 || event.keyCode == 76, !(event.window?.firstResponder is NSText), workspace?.naming == nil else { return false }
        apply()
        return true
    }

    func modelChanged() {
        guard let id = workspace?.modelId, id != shown else { return }
        shown = id
        // the exact model after its draft: what is typed stays
        if isOn, let own, let now = box(part), simd_distance(own.low, now.low) < 0.1, simd_distance(own.high, now.high) < 0.1 { return }
        if isOn { stop() }
    }

    var copies: Copies? {
        guard isOn, let pattern, let workspace, let report = workspace.engine?.report, let its = (report.parts + report.references).first(where: { $0.name == part }) else { return nil }
        return Copies(part: part, color: workspace.color(of: its), places: pattern.places)
    }

    func apply() {
        guard isOn, isReady, let pattern, let workspace else { return }
        busy = true
        Task {
            let problem = await workspace.copied(part, pattern.way)
            busy = false
            if let problem, isOn { self.problem = problem } else { stop() }
        }
    }
}

struct CopyAsked: Encodable { let part: String; let way: CopyRequest.Way }

// the pattern and its sizes, along the bottom of the model
struct RepeatBar: View {
    @ObservedObject var tool: RepeatTool

    var body: some View {
        if tool.isOn, let now = tool.pattern {
            let pattern = Binding { tool.pattern ?? now } set: { if tool.pattern != nil { tool.pattern = $0 } }  // Binding($tool.pattern) crashes as it closes
            VStack(alignment: .leading, spacing: 10) {
                Text(tool.text).font(Theme.small).foregroundStyle(tool.isBad ? Theme.bad : Theme.text).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Picker("Pattern", selection: pattern.kind) {
                        Text("Four corners").tag(PartPattern.Kind.corners)
                        Text("Row").tag(PartPattern.Kind.row)
                        Text("Around the middle").tag(PartPattern.Kind.around)
                    }
                    .labelsHidden().fixedSize()
                    switch now.kind {
                    case .corners:
                        Group { field("width", pattern.width, 84); field("depth", pattern.depth, 84) }
                            .help("Between the parts, from middle to middle: a number, or a formula with the assembly's sizes such as width - 10")
                    case .row:
                        field("count", pattern.count, 36)
                        field("every", pattern.spacing, 48).help("From the middle of one to the middle of the next")
                        Text("mm").font(Theme.small).foregroundStyle(Theme.label)
                    case .around: field("count", pattern.count, 36)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    if now.kind == .row {
                        Picker("Direction", selection: pattern.axis) {
                            Text("left to right").tag(CopyRequest.Axis.x)
                            Text("front to back").tag(CopyRequest.Axis.y)
                        }
                        .labelsHidden().fixedSize()
                    }
                    Spacer(minLength: 0)
                    Button("Cancel") { tool.stop() }.buttonStyle(WebButton()).fixedSize().help("Esc")
                    Button("Apply") { tool.apply() }.buttonStyle(WebButton(primary: true)).fixedSize().help("Return").disabled(!tool.isReady).opacity(tool.isReady ? 1 : 0.5)
                }
            }
            .disabled(tool.busy)
            .frame(maxWidth: 440)
            .panel()
        }
    }

    private func field(_ name: String, _ value: Binding<String>, _ width: CGFloat) -> some View {
        HStack(spacing: 6) {
            Text(name).font(Theme.small).foregroundStyle(Theme.label)
            TextField("", text: value).textFieldStyle(.roundedBorder).frame(width: width).onSubmit(tool.apply).accessibilityLabel(name)
        }
    }
}
