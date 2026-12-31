import AppKit
import StudioCore
import SwiftUI

// A tool that takes the clicks on the model while it is on, one at a time
@MainActor
protocol ModelTool: AnyObject {
    typealias Hit = ModelHit
    var isOn: Bool { get }
    func stop()
    func click(_ hit: Hit?, adding: Bool, twice: Bool)
    func hover(_ hit: Hit?)
    func pressed(_ event: NSEvent) -> Bool  // a key, true when it was for this
    func modelChanged()
    var shown: String? { get }  // the report it knows the meshes of
}

extension ModelTool {
    func hover(_ hit: Hit?) {}
}

// a place on the model. triangle: of the part's mesh; reach: how far from a line a click still means it
struct ModelHit { let part: String; let point: SIMD3<Double>; let triangle: Int; let reach: Double }

extension Workspace {
    var tools: [any ModelTool] { [edges, hole, push] }

    // it was turned on, so the others aren't
    func took(_ tool: any ModelTool) {
        guard steps.shown == nil else { return tool.stop() }  // they write for the whole part
        for other in tools where other !== tool { other.stop() }
        clearPick()
        selected = nil
    }

    // the struct that makes a part, and what to say of the others it makes; nil when it has no code of its own
    func owner(of part: String) -> (name: String, also: String)? {
        let all = engine?.report.map { $0.parts + $0.references } ?? []
        guard let owner = all.first(where: { $0.name == part })?.owner, !owner.isEmpty else { return nil }
        let count = all.filter { $0.owner == owner }.count
        return (owner, count > 1 ? ". All \(count) parts made by \(owner) get it" : "")
    }

    enum FoundRule { case answer(Engine.PickAnswer), problem(String) }

    // the rule for those points of the part as its code makes it. what: is looked for; verb: what is done with it
    func rule(for part: String, _ points: [SIMD3<Double>], reach: Double, _ what: String, to verb: String) async -> FoundRule {
        guard let engine, let owner = owner(of: part)?.name else { return .problem("The builder isn't running") }
        let pick = Engine.PickRequest.Pick(file: "code2cad-\(owner)", line: 1, part: part, points: points.map { [$0.x, $0.y, $0.z] }, reach: reach)
        switch await engine.pick(.init(values: values, pick: pick)) {
        case .offline: return .problem("The builder isn't running")
        case .busy: return .problem("Wait for the code to compile, then click again")
        case .failed: return .problem("The \(what) could not be found")
        case .answer(let answer):
            guard let error = answer.error else { return .answer(answer) }
            return .problem(error.contains("code2cad-") ? "The body of \(owner) isn't one solid with its modifiers, \(verb) it in the code" : error)
        }
    }

    // which way a part stands that its code turned, nil when it can't be told
    func axes(of part: String, _ faces: PartFaces, mirrors: Bool, to verb: String) async throws -> PartAxes? {
        try await PartAxes.find(faces, mirrors: mirrors) { points in
            switch await rule(for: part, points, reach: 0.001, "side", to: verb) {
            case .answer(let answer): return answer.rule ?? ""
            case .problem(let problem): throw ConfigError(problem)
            }
        }
    }
}

// the tools that change the shape, among the others
struct ShapeButtons: View {
    @ObservedObject var edges: EdgeTool
    @ObservedObject var hole: HoleTool
    @ObservedObject var push: PushTool
    @ObservedObject var steps: StepsTool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Shape").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.label)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(EdgeTool.Kind.allCases, id: \.self) { kind in
                    button(kind.title, "\(kind.title) (\(kind.key.uppercased()))", on: edges.kind == kind, ShapeIcon(kind: kind)) { edges.toggle(kind) }
                }
                button("Hole", "Hole or cutout", on: hole.isOn, Image(systemName: "circle.square").font(.system(size: 13))) { hole.toggle() }
                button("Pull", "Push and pull (P)", on: push.isOn, Image(systemName: "arrow.up.and.down").font(.system(size: 12))) { push.toggle() }
            }
            .disabled(steps.shown != nil).opacity(steps.shown != nil ? 0.5 : 1)
            .help(steps.shown != nil ? "These work on the whole part, as its code makes it: go back to now first" : "")
        }
    }

    private func button(_ title: String, _ help: String, on: Bool, _ icon: some View, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                icon.frame(width: 14, height: 14)
                Text(title).font(Theme.small).fixedSize()
            }
            .frame(maxWidth: .infinity, minHeight: 26)
            .foregroundStyle(on ? Theme.accent : Theme.dim)
            .background(on ? Theme.accentSoft : Theme.muted, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
