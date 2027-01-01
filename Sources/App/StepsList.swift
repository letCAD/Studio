import StudioCore
import SwiftUI

// the steps of the open part, under its row: a click shows the part as it was after one, a drag tries it in another place
struct StepsList: View {
    @ObservedObject var steps: StepsTool
    let caret: StepsTool.Path?  // the step it is in
    @State private var dragged: (from: Int, to: Int)?  // places in the order shown
    private static let height = 24.0

    var body: some View {
        let rows = steps.rows, order = rows.filter { $0.id.count == 1 }.map { $0.id[0] }
        let heights = order.map { n in Double(rows.count { $0.id[0] == n }) * Self.height }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { row in
                let n = row.id[0], at = order.firstIndex(of: n)!, moves = row.id.count == 1 && steps.canMove(n) ? row.step.moves : nil
                StepRow(steps: steps, row: row, atCaret: caret == row.id, place: at, moves: moves)
                    .frame(height: Self.height)
                    .opacity(dragged?.from == at ? 0.4 : 1)
                    .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .named("steps"))
                        .onChanged { if let moves { dragged = (at, StepsShown.place($0.location.y, at, heights: heights, within: moves)) } }
                        .onEnded { _ in
                            if let dragged, dragged.to != at { steps.tryMove(n, to: dragged.to) }
                            dragged = nil
                        }, including: moves == nil ? .subviews : .all)
            }
        }
        .overlay(alignment: .top) {
            if let dragged, dragged.to != dragged.from {
                Rectangle().fill(Theme.accent).frame(height: 2).offset(y: heights[..<(dragged.to + (dragged.to > dragged.from ? 1 : 0))].reduce(0, +) - 1)
            }
        }
        .coordinateSpace(name: "steps")
        .padding(.leading, 14).padding(.bottom, 4)
    }
}

private struct StepRow: View {
    @ObservedObject var steps: StepsTool
    let row: StepsTool.Row
    let atCaret: Bool
    let place: Int  // in the order shown, of the part's own step it is in
    let moves: [Int]?  // where it can go
    @State private var isOver = false

    var body: some View {
        let step = row.step, n = row.id[0], isOwn = row.id.count == 1, here = steps.here, off = steps.off.contains(n)
        let isShown = isOwn && here.map { !$0.atEnd && $0.step == place } == true
        let broke = steps.state.problem.map { here != nil && !$0.whole && $0.step == place } == true, moved = isOwn && here?.move?.from == n
        HStack(spacing: 5) {
            Button { steps.fold(row.id) } label: {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(steps.isUnfolded(row.id) ? 90 : 0))
                    .frame(width: 10, height: 20).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(step.steps.isEmpty).opacity(step.steps.isEmpty ? 0 : 1)
            .help(steps.isUnfolded(row.id) ? "Fold \(step.title)" : "Unfold \(step.title)")
            Image(systemName: Self.symbols[step.kind] ?? "chevron.left.forwardslash.chevron.right").font(.system(size: 11)).frame(width: 16).foregroundStyle(broke ? Theme.bad : Theme.dim)
            Text(step.title).font(Theme.small).fontWeight(.medium).strikethrough(off).foregroundStyle(broke ? Theme.bad : moved ? Theme.accent : Theme.text).fixedSize()
            Text(step.detail).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.dim).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            if step.removes, isOwn, isOver { button("trash", "Remove \(step.title) from the code") { steps.remove(n) } }
            if step.switches, isOwn, isOver || off { button(off ? "eye.slash" : "eye", off ? "Show the part with this step" : "Show the part without this step") { steps.turn(n) } }
        }
        .padding(.leading, CGFloat(row.id.count - 1) * 14).padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
        .opacity(off || here.map { !$0.atEnd && place > $0.step } == true ? 0.45 : 1)
        .background(isShown || moved || steps.chosen == row.id ? Theme.accentSoft : isOver ? Theme.muted : .clear, in: RoundedRectangle(cornerRadius: 5))
        .overlay(alignment: .leading) { if atCaret { Capsule().fill(Theme.accent).frame(width: 2).padding(.vertical, 4) } }
        .contentShape(Rectangle())
        .onHover { over in
            isOver = over
            if over { steps.pointed = row.id } else if steps.pointed == row.id { steps.pointed = nil }
        }
        .onTapGesture { steps.click(row) }
        .help("\(step.sketch == nil ? "" : "Open its 2D sketch: ")\(step.file), line \(step.line)")
        .accessibilityAddTraits(.isButton)
        .contextMenu {
            if let moves {
                MenuButton("Try It Earlier", WebIcon.up) { steps.tryMove(n, to: place - 1) }.disabled(place <= moves[0])
                MenuButton("Try It Later", WebIcon.down) { steps.tryMove(n, to: place + 1) }.disabled(place >= moves[1])
            }
            if step.switches, isOwn { MenuButton(off ? "Show With This Step" : "Show Without This Step", WebIcon.eye) { steps.turn(n) } }
            if step.removes, isOwn { MenuButton("Remove From the Code", WebIcon.bin) { steps.remove(n) } }
        }
    }

    private func button(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 11)).frame(width: 20, height: 20).foregroundStyle(Theme.label).contentShape(Rectangle()) }
            .buttonStyle(.plain).help(help)
    }

    private static let symbols = [
        "shape": "cube", "round": "app", "hollow": "tray", "cut": "circle.square", "add": "plus", "move": "arrow.up.and.down.and.arrow.left.and.right",
        "look": "drop", "logic": "arrow.triangle.branch",
    ]
}

// along the bottom while a part isn't shown as its code makes it
struct StepsBar: View {
    @ObservedObject var steps: StepsTool
    let several: Bool  // parts, so it says which one

    var body: some View {
        if let shown = steps.shown {
            let state = steps.state, note = note(shown), isBad = state.problem != nil || state.unkept != nil || state.broken != nil
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(shown)).font(Theme.small).fontWeight(.medium)
                    if !note.isEmpty { Text(note).font(Theme.tiny).foregroundStyle(isBad ? Theme.bad : Theme.dim).help(state.problem?.text ?? state.broken ?? "") }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if state.busy { ProgressView().controlSize(.small) }
                if shown.move != nil {
                    let can = !state.impossible && !state.writing && (!state.busy || state.problem != nil)
                    Button("Cancel") { steps.cancelMove() }.buttonStyle(WebButton()).fixedSize().help("Esc")
                    Button("Apply") { steps.applyMove() }.buttonStyle(WebButton(primary: true)).fixedSize().disabled(!can).opacity(can ? 1 : 0.5).help("Move it in the code")
                } else {
                    if shown.isTurned {
                        Button("Keep in the code") { steps.keep() }.buttonStyle(WebButton()).fixedSize().disabled(state.writing).help("The steps that are off become comments")
                        Button(shown.part.off.isEmpty ? "Show all" : "As in the code") { steps.showAll() }.buttonStyle(WebButton()).fixedSize()
                    }
                    if !shown.isTurned || !shown.atEnd { Button("Back to now") { steps.now() }.buttonStyle(WebButton()).fixedSize().help("Esc") }
                }
            }
            .frame(maxWidth: 520)
            .panel()
        }
    }

    private func title(_ shown: StepsShown) -> String {
        let line = shown.line
        if several { return "\(shown.part.label)\(shown.move == nil ? "" : ":") \(line)" }
        return line.prefix(1).uppercased() + line.dropFirst()
    }

    private func note(_ shown: StepsShown) -> String {
        let state = steps.state
        if let unkept = state.unkept { return unkept }
        if let problem = state.problem { return shown.words(of: problem) }
        if let broken = state.broken { return "With this step the part can't be made to its end: \(StepsShown.firstSentence(broken)). ⌘Z takes it back" }
        if state.slow { return shown.move == nil ? "compiling its steps, this takes longest the first time" : "compiling the part with its steps in this order" }
        if shown.move != nil { return state.same && !state.busy ? "the part looks the same" : "" }
        return state.flat ? "only a sketch yet, shown as a thin sheet" : state.needed ? "it makes the solid, so it stays" : ""
    }
}
