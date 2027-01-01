import StudioCore
import SwiftUI

// A model's window: sizes and parts on the left, the model in the middle, its code on the right
struct ProjectWindow: View {
    @StateObject private var workspace: Workspace
    @Environment(\.openWindow) private var openWindow

    init(folder: URL) {
        _workspace = StateObject(wrappedValue: Workspace(folder: folder))
    }

    var body: some View {
        Group {
            if let engine = workspace.engine {
                ModelScreen(workspace: workspace, engine: engine)
            } else {
                Group {
                    if !workspace.choices.isEmpty {
                        ChooseModel(workspace: workspace)
                    } else if let problem = workspace.problem {
                        Message(title: "Nothing to open", text: problem, symbol: "questionmark.folder")
                    } else {
                        ProgressView("Reading the package…").frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .background(InFront(workspace: workspace, shown: MenuState()))
            }
        }
        .frame(minWidth: Theme.isGlass && workspace.showSide && workspace.showCode ? 1080 : 900, minHeight: 560)
        .navigationTitle(workspace.name)
        .navigationSubtitle(workspace.unsaved ? "Edited" : "")
        .onAppear { workspace.locate() }
        .onDisappear { workspace.stop() }
        // another folder dropped here opens in its own window
        .dropDestination(for: URL.self) { urls, _ in
            urls.forEach { openWindow(value: $0) }
            return !urls.isEmpty
        }
        .alert(workspace.notice ?? "", isPresented: Binding(get: { workspace.notice != nil }, set: { if !$0 { workspace.notice = nil } })) {
            Button("OK") { workspace.notice = nil }
        }
    }
}

// a folder holding several models, like a package with one per target
private struct ChooseModel: View {
    @ObservedObject var workspace: Workspace

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a model").font(.title2.bold())
            Text(workspace.folder.path).foregroundStyle(.secondary)
            List(workspace.choices, id: \.path) { model in
                Button {
                    workspace.open(URL(fileURLWithPath: model.path))
                } label: {
                    HStack(spacing: 10) { ModelPicture(folder: URL(fileURLWithPath: model.path)); Text(model.name) }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 3)
            }
        }
        .padding(24)
        .frame(maxWidth: 560, maxHeight: .infinity)
    }
}

// The browser viewer's layout: sizes on the left, the model in the middle with floating panels, the code on the right
private struct ModelScreen: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine
    @AppStorage("code2cad.side-width") private var width = 340.0
    @AppStorage("code2cad.code-width") private var codeWidth = 0.0  // 0 is as the browser's, a third of the window
    @State private var pulled: Double?  // how wide the panel was when its edge was taken

    var body: some View {
        Group { if Theme.isGlass { over } else { beside } }
        .onChange(of: engine.report?.id) { _ in workspace.reportChanged() }
        .onChange(of: engine.files) { _ in workspace.reportChanged(); workspace.codeChanged() }
        .onChange(of: engine.state?.error != nil && engine.state?.building == nil) { failed in if failed { workspace.buildFailed() } }
        .onChange(of: engine.state?.colors ?? []) { _ in workspace.refreshShared() }
        .onExitCommand { workspace.showSettings ? workspace.showSettings = false : workspace.flat.isOpen ? workspace.flat.leave() : workspace.ask.suggested != nil ? workspace.ask.hide() : workspace.tests.drawing != nil ? workspace.tests.hideResult() : workspace.steps.shown == nil ? workspace.clearPick() : workspace.steps.leave() }
        .sheet(item: $workspace.naming) { NameSheet(asked: $0) }
        .background(InFront(workspace: workspace, shown: MenuState(unsaved: workspace.unsaved, canExport: engine.report != nil, showCode: workspace.showCode, showSide: workspace.showSide)))
        .toolbar {
            ToolbarItemGroup {
                Button { workspace.openInBrowser() } label: { Label("Browser", systemImage: "safari") }
                    .help("Open this model in the browser viewer too")
                    .disabled(engine.url == nil)
                Button { workspace.showCode.toggle() } label: { Label("Code", systemImage: "sidebar.right") }
                    .help("Show or hide the code (⌥⌘0)")
            }
        }
    }

    private var side: Sidebar { Sidebar(workspace: workspace, engine: engine, ask: workspace.ask, tests: workspace.tests) }
    private var code: CodePane { CodePane(workspace: workspace, engine: engine, steps: workspace.steps, ask: workspace.ask) }
    private func model(_ aside: CGFloat = 0) -> Viewport {
        Viewport(workspace: workspace, engine: engine, edges: workspace.edges, steps: workspace.steps, ask: workspace.ask, tests: workspace.tests, move: workspace.move, repeater: workspace.repeater, measure: workspace.measure, flat: workspace.flat, aside: aside)
    }

    // the left panel over the 3D view, which runs on behind it
    private var over: some View {
        GeometryReader { all in
            let aside = workspace.showSide ? width + 10 : 0, most = max(all.size.width - aside - 380, 340)
            let wide = min(max(codeWidth == 0 ? max(380, all.size.width * 0.34) : codeWidth, 340), most)
            HStack(spacing: 0) {
                model(aside)
                if workspace.showCode { code.frame(width: wide).overlay(alignment: .leading) { edge(wide, -1, 340...most) { codeWidth = $0 } } }
            }
            .overlay(alignment: .leading) {
                if workspace.showSide {
                    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
                    side.clipShape(shape).contentShape(shape).glass(shape)
                        .overlay(alignment: .trailing) { edge(width, 1, 300...420) { width = $0 } }
                        .frame(width: width).padding(.leading, 10).padding(.vertical, 10)
                }
            }
        }
    }

    // before macOS 26
    private var beside: some View {
        HSplitView {
            if workspace.showSide { side.background(Theme.bg).frame(minWidth: 300, idealWidth: 340, maxWidth: 420) }
            model().frame(minWidth: 380)
            if workspace.showCode { code.frame(minWidth: 340, idealWidth: 460) }
        }
    }

    // pulls a panel wider
    private func edge(_ now: Double, _ way: Double, _ range: ClosedRange<Double>, _ set: @escaping (Double) -> Void) -> some View {
        Rectangle().fill(.clear).frame(width: 8).contentShape(Rectangle())
            .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { pulled = pulled ?? now; set(min(max(pulled! + way * $0.translation.width, range.lowerBound), range.upperBound)) }
                .onEnded { _ in pulled = nil })
    }
}

// MARK: - the model

private struct Viewport: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine
    @ObservedObject var edges: EdgeTool
    @ObservedObject var steps: StepsTool
    @ObservedObject var ask: AskTool
    @ObservedObject var tests: TestTool
    @ObservedObject var move: MoveTool
    @ObservedObject var repeater: RepeatTool
    @ObservedObject var measure: MeasureTool
    @ObservedObject var flat: FlatTool
    let aside: CGFloat  // how much of it the left panel covers

    var body: some View {
        let bent = tests.bent
        ZStack {
            // the browser's soft glow behind the model
            GeometryReader { geometry in
                RadialGradient(colors: [Theme.color(0xffffff, 0x27272a), Theme.view], center: UnitPoint(x: 0.5, y: 0.4),
                               startRadius: 0, endRadius: max(geometry.size.width, geometry.size.height) * 0.6)
            }
            .padding(.horizontal, -aside)
            ModelView(report: engine.report, meshes: engine.meshes.merging(steps.meshes) { $1 }, colors: partColors, hidden: workspace.hiddenParts, selected: workspace.selected,
                      resetToken: workspace.resetToken, look: workspace.look, spread: workspace.explode, offsets: workspace.offsets, clear: workspace.clearness, cut: workspace.cutAxis.map { Cut(axis: $0, at: workspace.cutAt, flipped: workspace.cutFlipped) },
                      overlays: overlays, fitMeshes: engine.fitMeshes,
                      changeMeshes: Dictionary(workspace.changes.filter { steps.meshes[$0.name] == nil }.map { ($0.name, $0.mesh) }, uniquingKeysWith: { a, _ in a }),
                      changed: steps.drawn, leave: flat.isOpen ? { flat.leave() } : ask.suggested != nil ? { ask.hide() } : steps.shown == nil ? nil : { steps.leave() }, suggested: ask.suggested, bent: bent, pressed: ask.suggested == nil && steps.shown == nil ? tests.marks : [], copies: repeater.copies, sketch: workspace.instant && steps.shown == nil && bent == nil ? workspace.sketch : nil, names: workspace.names, tools: flat.isOpen ? [] : workspace.tools, marks: measure.isOn ? measure.marks : [edges.selected, edges.hovered], aside: aside) { part, point, reach, option, shift in
                if option, let part { workspace.pick(part: part, point: point, reach: reach, adding: shift) } else {
                    workspace.selected = part
                    guard let part else { return }
                    workspace.revealCode(of: part)  // as the browser: click a part to see its code
                    workspace.findStep(of: part, at: point)
                }
            } keys: { workspace.pressed($0) } released: { workspace.exploder.release() } menu: { name in
                (engine.report.map { $0.parts + $0.references } ?? []).first { $0.name == name }.map(workspace.actions) ?? []
            }
            .padding(.horizontal, -aside)  // as far on both sides, so that its middle is that of what is seen
            .opacity(engine.report == nil ? 0.35 : 1)
            if ask.suggested == nil, bent == nil { NamesOverlay(names: workspace.names) }
            HoleOverlay(tool: workspace.hole, offsets: workspace.offsets)
            PushOverlay(tool: workspace.push, offsets: workspace.offsets)
            MoveOverlay(tool: move, offsets: workspace.offsets)
            SketchOverlay(tool: workspace.draw, offsets: workspace.offsets)
            MeasureOverlay(tool: measure, offsets: workspace.offsets, isLate: measure.isLate)
            FlatView(flat: flat, below: workspace.showSide ? 0 : 36).background { if flat.isOpen { Theme.bg.padding(.leading, -aside) } }
            if let report = engine.report {
                VStack {
                    HStack(alignment: .top) {
                        if flat.isOpen, !flat.isBeside { EmptyView() } else if bent != nil { TestCard(tool: tests) } else {
                            VStack(alignment: .leading, spacing: 8) {
                                LayersPanel(workspace: workspace, report: report, steps: steps).besideNames()
                                    .disabled(ask.suggested != nil).opacity(ask.suggested == nil ? 1 : 0.4)  // they are the model's own
                                EdgeBar(tool: edges).besideNames()
                            }
                        }
                        Spacer(minLength: 12)
                    }
                    Spacer()
                    Group {
                        Notes(workspace: workspace, engine: engine).besideNames()
                        // the tools' bars and a test's result are in the same place
                        if !flat.isOpen, bent == nil, edges.kind == nil, repeater.copies == nil, !workspace.tools.contains(where: \.isOn) {
                            TimingPanel(engine: engine).besideNames().frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if ask.suggested != nil { suggestion.besideNames() }
                        HoleBar(tool: workspace.hole).besideNames()
                        PushBar(tool: workspace.push).besideNames()
                        MoveBar(tool: move).besideNames()
                        SketchBar(tool: workspace.draw).besideNames()
                        RepeatBar(tool: repeater).besideNames()
                        TestBar(tool: tests).besideNames()
                        MeasureBar(tool: measure, isLate: measure.isLate).besideNames()
                        StepsBar(steps: steps, several: report.layers.filter { layer in report.parts.contains { $0.layer == layer.label } }.count > 1).besideNames()
                    }
                    .padding(.trailing, flat.isOpen ? 0 : 126)  // beside the view cube
                }
                .padding(14).padding(.top, workspace.showSide ? 0 : 36)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)  // a wide one doesn't move the rest
                if !flat.isOpen { tools(report) }
            }
            Loader(engine: engine)
            if !workspace.showSide { SideButton(workspace: workspace, engine: engine).padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
        }
        .coordinateSpace(name: NamesOverlay.space)
        .onPreferenceChange(PanelFrames.self) { workspace.names.panels = $0 }
        .padding(.leading, aside)
        .clipped()
    }

    // down the right side, and the view cube under them
    private func tools(_ report: Report) -> some View {
        ZStack(alignment: .bottomTrailing) {
            ToolBars(workspace: workspace).padding([.top, .trailing], 14).padding(.bottom, 172)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            if flat.isThere {
                Button { flat.toggle() } label: {
                    HStack(spacing: 7) { WebIcon.flat.scaleEffect(16 / 18); Text("Sketch").font(Theme.font) }
                        .padding(.horizontal, 12).frame(height: 32)
                        .glass(Capsule(), isFlat: true)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("See the model’s 2D sketches")
                .besideNames()
                .padding(.trailing, 14).padding(.bottom, 132)
            }
            ViewCube(workspace: workspace, views: report.views ?? [], compass: workspace.names.compass).besideNames().padding(10)
        }
    }

    private var suggestion: some View {
        HStack(spacing: 10) {
            Text(ask.used == nil ? "Suggested, not in your code yet" : "In your code, building it…").font(Theme.small).fontWeight(.medium).padding(.vertical, 5)
            if ask.used == nil { Button("Show mine") { ask.hide() }.buttonStyle(WebButton(height: 26)).fixedSize().help("Esc") }
        }
        .padding(.leading, 14).padding(.trailing, ask.used == nil ? 5 : 14).padding(.vertical, 5)
        .glass(Capsule(), line: Theme.tint, isFlat: true)
    }

    private var partColors: [String: Int] {
        guard let report = engine.report else { return [:] }
        return Dictionary((report.parts + report.references).map { ($0.name, workspace.color(of: $0)) }, uniquingKeysWith: { a, _ in a })
    }

    private var overlays: Overlays {
        var o = Overlays()
        if workspace.offsets.isEmpty, steps.shown == nil, let summary = workspace.fitSummary, let fits = engine.report?.clearance?.fits {
            o.fits = summary.items.compactMap { item in item.index < fits.count ? (item, fits[item.index]) : nil }
        }
        o.pickedFit = workspace.pickedFit
        o.changes = workspace.changes.map(\.name).filter { steps.meshes[$0] == nil }
        o.edges = workspace.pickedEdges
        return o
    }
}

// while there is no model to show yet: a card in the middle, as the browser's loader
private struct Loader: View {
    @ObservedObject var engine: Engine

    var body: some View {
        if engine.report == nil {
            switch engine.phase {
            case .failed(let text):
                Message(title: "Could not open the model", text: text, symbol: "exclamationmark.triangle", log: engine.log)
            case .compiling, .starting:
                card("Compiling \(engine.project.lastPathComponent)…", "Some seconds the first time, or a few minutes after an update of Studio")
            case .running:
                if engine.state?.error == nil { card("Building the model…", nil) }
            }
        }
    }

    private func card(_ title: String, _ detail: String?) -> some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.regular).tint(Theme.tint)
            Text(title).font(.system(size: 13, weight: .medium))
            if let detail { Text(detail).font(Theme.small).foregroundStyle(Theme.dim) }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .panel()
    }
}

// the layers, as the browser's panel: an eye, the colour (a picker when the code marks it), the name, "alone", and how see-through;
// each layer's parts under it, to select, hide, isolate or export one
private struct LayersPanel: View {
    @ObservedObject var workspace: Workspace
    let report: Report
    @ObservedObject var steps: StepsTool
    @State private var open: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        let printed = report.layers.filter { layer in report.parts.contains { $0.layer == layer.label } }
                        let bought = report.layers.filter { layer in !printed.contains(layer) && report.references.contains { $0.layer == layer.label } }
                        section("Parts", printed, first: true)
                        section("Reference", bought, first: printed.isEmpty)
                    }
                }
                .onChange(of: steps.open) { label in if let label { scroll.scrollTo(label, anchor: .top) } }
            }
            .frame(maxHeight: 340)
            .fixedSize(horizontal: false, vertical: report.layers.count + open.count + steps.rows.count < 11)
            HStack(spacing: 10) {
                Text("Opacity").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.label)
                WebSlider(value: Binding(get: { 1 - workspace.seeThrough }, set: { workspace.seeThrough = 1 - $0 }), range: 0...1)
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, -14) }
        }
        .frame(width: 270, alignment: .leading)
        .panel()
    }

    @ViewBuilder private func section(_ title: String, _ layers: [Report.Layer], first: Bool) -> some View {
        if !layers.isEmpty {
            HStack {
                Text(title.uppercased()).font(.system(size: 11, weight: .medium)).kerning(0.6).foregroundStyle(Theme.dim)
                Spacer()
                if first { AddMenu(workspace: workspace) }
            }
            .padding(.top, first ? 0 : 10).padding(.bottom, 4)
            ForEach(layers, id: \.label) { layer in
                row(layer).id(layer.label)
                if steps.open == layer.label { StepsList(steps: steps, caret: steps.at(workspace.caret, in: workspace.file)) }
                if open.contains(layer.label) {
                    ForEach((report.parts + report.references).filter { $0.layer == layer.label }) { partRow($0) }
                }
            }
        }
    }

    private func row(_ layer: Report.Layer) -> some View {
        let off = workspace.layersOff.contains(layer.label)
        let aside = workspace.isolated != nil && workspace.isolated != layer.label
        let alone = workspace.isolated == layer.label && workspace.isolatedPart == nil
        let parts = (report.parts + report.references).filter { $0.layer == layer.label }
        return HStack(spacing: 6) {
            Button { steps.toggle(layer.label) } label: {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.dim)
                    .rotationEffect(.degrees(steps.open == layer.label ? 90 : 0)).frame(width: 12, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!steps.has(layer.label)).opacity(steps.has(layer.label) ? 1 : 0)  // its place stays, so the names are level
            .help("\(steps.open == layer.label ? "Hide" : "Show") the steps of \(layer.label)")
            Button {
                if off { workspace.layersOff.remove(layer.label) } else { workspace.layersOff.insert(layer.label) }
            } label: {
                Image(systemName: off ? "eye.slash" : "eye").font(.system(size: 12)).frame(width: 26, height: 24)
                    .foregroundStyle(off ? Theme.dim : Theme.text)
            }
            .buttonStyle(.plain)
            .help(off ? "Show" : "Hide")
            Swatch(workspace: workspace, layer: layer, color: parts.first.map { workspace.color(of: $0) } ?? layer.color)
            Button {
                if open.contains(layer.label) { open.remove(layer.label) } else { open.insert(layer.label) }
            } label: {
                HStack(spacing: 4) {
                    Text(layer.label).font(Theme.small).lineLimit(1)
                    if parts.count > 1 { Text("\(parts.count)").font(Theme.tiny).foregroundStyle(Theme.dim) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Show its parts")
            Button { workspace.isolate(layer: layer.label) } label: {
                Image(systemName: "scope").font(.system(size: 12)).frame(width: 24, height: 24)
                    .foregroundStyle(alone ? Theme.accent : Theme.dim)
                    .background(alone ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help(alone ? "Show all" : "Show \(layer.label) alone: changes build only it, without the checks")
            WebSlider(value: Binding(get: { 1 - (workspace.layerClear[layer.label] ?? 0) }, set: { workspace.layerClear[layer.label] = 1 - $0 }), range: 0...1)
                .frame(width: 48)
                .help("Opacity")
        }
        .opacity(off || aside ? 0.4 : 1)
        .padding(.horizontal, 6)
        .padding(.vertical, 1)
        .background(parts.contains { $0.name == workspace.selected } ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
    }

    private func partRow(_ part: Report.Part) -> some View {
        let hidden = workspace.hidden.contains(part.name)
        let selected = workspace.selected == part.name
        return HStack(spacing: 8) {
            Button {
                if hidden { workspace.hidden.remove(part.name) } else { workspace.hidden.insert(part.name) }
            } label: {
                Image(systemName: hidden ? "eye.slash" : "eye").font(.system(size: 11)).frame(width: 22, height: 20)
                    .foregroundStyle(hidden ? Theme.dim : Theme.label)
            }
            .buttonStyle(.plain)
            Text(part.name.replacingOccurrences(of: "_", with: " ")).font(Theme.small).fontWeight(selected ? .semibold : .regular).lineLimit(1)
            Spacer()
            if workspace.isolatedPart == part.name { Image(systemName: "scope").font(.system(size: 11)).foregroundStyle(Theme.accent) }
        }
        .opacity(hidden ? 0.45 : 1)
        .padding(.leading, 28).padding(.trailing, 6)
        .background(selected ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture {
            workspace.selected = selected ? nil : part.name
            if !selected { workspace.revealCode(of: part.name) }
        }
        .contextMenu { PartMenu(actions: workspace.actions(for: part)) }
    }
}

// a cube or a cylinder beside the model
private struct AddMenu: View {
    let workspace: Workspace

    var body: some View {
        Menu {
            MenuButton("Cube…", WebIcon.cube) { workspace.askToAdd(.cube) }
            MenuButton("Cylinder…", WebIcon.cylinder) { workspace.askToAdd(.cylinder) }
        } label: {
            Image(systemName: "plus").font(.system(size: 12, weight: .medium))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Add a part")
    }
}

// a layer's colour; when the code gives it, a picker that writes the new colour there
private struct Swatch: View {
    @ObservedObject var workspace: Workspace
    let layer: Report.Layer
    let color: Int

    var body: some View {
        let square = RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: nsColor(color)))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.black.opacity(0.12)))
            .frame(width: 12, height: 12)
        if workspace.colorMark(ofLayer: layer.label) != nil {
            square.overlay {
                ColorPicker("", selection: Binding(get: { Color(nsColor: nsColor(color)) }, set: { workspace.recolor(layer: layer.label, $0) }), supportsOpacity: false)
                    .labelsHidden().opacity(0.02)
            }
            .help("Change its colour in the code")
        } else {
            square
        }
    }
}

// along the bottom of the model: the instant preview's badge, the part shown alone, what an ⌥-click or a hovered size did
private struct Notes: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine

    var body: some View {
        VStack(spacing: 8) {
            if let note = workspace.pickNote {
                pill(Text(note.text).foregroundStyle(note.good ? Theme.text : Theme.bad))
            }
            if let note = workspace.changeNote, let label = engine.report?.values.first(where: { $0.key == workspace.hovered })?.label {
                pill(Text("\(Text(label).fontWeight(.semibold))  \(note)").foregroundStyle(Theme.pink))
            }
            if let error = engine.state?.error {
                pill(Text(error).foregroundStyle(Theme.bad).lineLimit(4))
            }
            if let sketch = workspace.sketch, workspace.instant {
                let issues = Array(Set(sketch.tree.issues ?? [])).sorted()
                HStack(spacing: 6) {
                    Text("Instant preview").fontWeight(.semibold).foregroundStyle(Theme.warn)
                    Text(workspace.typedShown ? "approximate, save the code for the exact model" : "approximate, the exact model is on its way").foregroundStyle(Theme.dim)
                    if !issues.isEmpty { Text("\(issues.count) not exact").font(Theme.tiny).foregroundStyle(Theme.warn) }
                }
                .font(Theme.small)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .glass(Capsule(), line: Theme.warn, dash: [4, 3], isFlat: true)
                .help((["Drawn on the GPU from the LetCAD code, before OpenCascade builds it. Rounding, hollowing and cuts are close."] + issues).joined(separator: "\n"))
            }
            if let isolated = workspace.isolatedPart?.replacingOccurrences(of: "_", with: " ") ?? workspace.isolated {
                HStack(spacing: 10) {
                    Text("Only \(isolated)").font(Theme.small)
                    Text("changes build only this, without the checks").font(Theme.tiny).foregroundStyle(Theme.dim)
                    Button("Show all") { workspace.isolate() }.buttonStyle(WebButton(height: 26)).fixedSize()
                }
                .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 5)
                .glass(Capsule(), isFlat: true)
            }
        }
        .frame(maxWidth: 560)
    }

    private func pill(_ text: some View) -> some View {
        text.font(Theme.small).textSelection(.enabled).lineLimit(3)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .glass(RoundedRectangle(cornerRadius: 8), isFlat: true)
    }
}

// a whole-window message, with what c2c printed when it helps
struct Message: View {
    let title: String
    let text: String
    let symbol: String
    var log: [String] = []

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 36)).foregroundStyle(.secondary)
            Text(title).font(.title3.bold())
            Text(text).multilineTextAlignment(.center).textSelection(.enabled).frame(maxWidth: 520)
            if !log.isEmpty {
                ScrollView {
                    Text(log.suffix(60).joined(separator: "\n")).font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                .frame(maxWidth: 640, maxHeight: 220)
                .padding(8)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - sizes

private struct Sidebar: View {
    enum Side: String { case sizes, files, checks, ask, tests }

    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine
    @ObservedObject var ask: AskTool
    @ObservedObject var tests: TestTool
    @AppStorage("code2cad.side") private var chosen = Side.sizes
    @State private var closed: Set<String> = []  // groups folded away
    @State private var advancedOpen: Set<String> = []
    @State private var constantsOpen = true

    var body: some View {
        VStack(spacing: 0) {
            Header(workspace: workspace, engine: engine)
            Rectangle().fill(Theme.line).frame(height: 1)
            sides
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(spacing: 0) {
                switch side {
                case .sizes: sizes(engine.report)
                case .files: ScrollView { FileTree(workspace: workspace, engine: engine).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 18) }
                case .checks: ScrollView { FitPanel(workspace: workspace, engine: engine).padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 18) }
                case .ask: ScrollView { AskPanel(ask: ask, engine: engine).padding(.horizontal, 18) }
                case .tests: ScrollView { TestPanel(tool: tests, engine: engine).padding(.horizontal, 18) }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .overlay(alignment: .bottom) {
                if workspace.showSettings {
                    ZStack(alignment: .bottom) {
                        Button { workspace.showSettings = false } label: { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHidden(true)
                        Settings(workspace: workspace, names: workspace.names).padding(.horizontal, 18).padding(.bottom, 8)
                    }
                }
            }
            Footer(workspace: workspace)
        }
        .onAppear { tests.isShown = side == .tests; if workspace.folders == nil { workspace.loadFolders() } }
        .onDisappear { tests.isShown = false }
        .onChange(of: side) { tests.isShown = $0 == .tests }
    }

    // the others once the server has answered
    private var side: Side { chosen == .ask && ask.page == nil || chosen == .tests && tests.page == nil || chosen == .files && workspace.folders?.top == nil || chosen == .checks && !workspace.checks ? .sizes : chosen }

    // one thing at a time; only the chosen icon has its name, and tests sit apart
    private var sides: some View {
        let fits = workspace.fitSummary?.items.map(\.kind) ?? [], failed = workspace.requirements.contains { $0.status == "failed" }
        return HStack(spacing: 2) {
            button(.sizes, "Sizes", #"<path d="M2 4.5h6.5M12 4.5h2M2 11.5h2M7.5 11.5H14M10.2 6.3a1.8 1.8 0 1 0 0-3.6 1.8 1.8 0 0 0 0 3.6zM5.8 13.3a1.8 1.8 0 1 0 0-3.6 1.8 1.8 0 0 0 0 3.6z"/>"#, "Sizes and constants",
                   mark: failed ? Self.red : nil, failed ? "a requirement is not met" : nil)
            if workspace.folders?.top != nil { button(.files, "Files", WebIcon.folder, "Files and other models") }
            if workspace.checks { button(.checks, "Fit", #"<path d="M8 14.2A6.2 6.2 0 1 0 8 1.8a6.2 6.2 0 0 0 0 12.4zM5.3 8.2l1.9 1.9 3.6-4"/>"#, "Fit between parts",
                   mark: fits.contains("overlap") ? Self.red : fits.contains("close") ? Self.orange : nil, fits.contains("overlap") ? "parts overlap" : fits.contains("close") ? "parts are too close" : nil) }
            if ask.page != nil { button(.ask, "Ask", #"<path d="M7 2.2l1.4 3.9 3.9 1.4-3.9 1.4L7 12.8 5.6 8.9 1.7 7.5l3.9-1.4zM12.6 10.6l.6 1.6 1.6.6-1.6.6-.6 1.6-.6-1.6-1.6-.6 1.6-.6z"/>"#, "Describe a part or a change in words") }
            Spacer(minLength: 0)
            if tests.page != nil { button(.tests, tests.tests.isEmpty ? "Tests" : "Tests \(tests.tests.count)", #"<path d="M6 1.8h4M6.8 1.8v4.4L2.9 12.6a1.1 1.1 0 0 0 1 1.6h8.2a1.1 1.1 0 0 0 1-1.6L9.2 6.2V1.8M4.7 10h6.6"/>"#, "How far a part bends when it is pressed or pinched") }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private static let red = Color(nsColor: nsColor(0xe11d1d)), orange = Color(nsColor: nsColor(0xf97316))

    private func button(_ one: Side, _ title: String, _ icon: String, _ help: String, mark: Color? = nil, _ wrong: String? = nil) -> some View {
        Button { chosen = one } label: {
            HStack(spacing: 7) {
                WebIcon(shapes: icon, width: 1.3)
                if side == one { Text(title).font(.system(size: 13, weight: .medium)).fixedSize() }
            }
            .padding(.horizontal, 8).frame(minWidth: 34, minHeight: 32)
            .foregroundStyle(side == one ? Theme.text : Theme.dim)
            .background(side == one ? Theme.muted : .clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .topLeading) { if let mark { Circle().fill(mark).frame(width: 7, height: 7).background(Circle().fill(Theme.bg).padding(-2)).offset(x: 20, y: 5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel([title, wrong].compactMap { $0 }.joined(separator: ", ")).accessibilityAddTraits(side == one ? .isSelected : [])
    }

    @ViewBuilder private func sizes(_ report: Report?) -> some View {
        if let isolated = workspace.isolated, let keys = workspace.reads[isolated], let all = report?.values.count {
            HStack(spacing: 8) {
                Text(workspace.allSizes ? "All sizes, \(isolated) alone" : "Sizes \(isolated) uses: \(keys.count) of \(all)")
                Spacer()
                Button(workspace.allSizes ? "Only \(isolated)'s" : "Show all") { workspace.allSizes.toggle() }
                    .buttonStyle(WebButton(height: 24)).fixedSize()
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.accent)
            .padding(.horizontal, 18).padding(.vertical, 8)
            .background(Theme.accentSoft)
            Rectangle().fill(Theme.line).frame(height: 1)
        }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                let menus = workspace.templateMenus
                ForEach(menus, id: \.owner) { templates($0, several: menus.count > 1) }
                ForEach(groups((report?.values ?? []).filter { workspace.listed($0.key) }), id: \.name) { group($0) }
                constants(workspace.requirements, report?.constants ?? [])
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 18)
        }
    }

    // the named versions in the code, above the sizes they set
    private func templates(_ menu: TemplateMenu, several: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(several ? "\(menu.owner) template" : "Template").font(.system(size: 13, weight: .semibold))
            Menu(menu.title) {
                ForEach(menu.templates, id: \.name) { template in
                    Button(template.label) { workspace.choose(template) }.disabled(template.problem != nil)
                }
            }
            .help("Moves the sliders to the values of a named version in your code")
            ForEach(menu.notes, id: \.self) { note in
                Text(note).font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
    }

    private func group(_ group: Group) -> some View {
        let open = !closed.contains(group.name)
        let changed = group.values.filter { size in workspace.values[size.key].map { $0 != workspace.committed(size) } ?? false }.count
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if open { closed.insert(group.name) } else { closed.remove(group.name) }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.dim)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Text(group.name).font(.system(size: 13, weight: .semibold))
                    Spacer()
                    if changed > 0 {
                        Text("\(changed) changed").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.warn)
                            .padding(.horizontal, 8).padding(.vertical, 1)
                            .background(Theme.warnSoft, in: Capsule())
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                ForEach(group.values.filter { $0.advanced != true }) { sizeRow($0) }
                let advanced = group.values.filter { $0.advanced == true }
                if !advanced.isEmpty {
                    let shown = advancedOpen.contains(group.name)
                    Button {
                        if shown { advancedOpen.remove(group.name) } else { advancedOpen.insert(group.name) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(shown ? 90 : 0))
                            Text("Advanced")
                        }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.dim)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                    if shown { ForEach(advanced) { sizeRow($0) } }
                }
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    // what the design must meet, then the numbers the code keeps in a `let`, after the sliders so that many of them never push those down
    @ViewBuilder private func constants(_ requirements: [Report.Requirement], _ constants: [Report.Constant]) -> some View {
        let failed = requirements.count { $0.status == "failed" }
        if !requirements.isEmpty || !constants.isEmpty { VStack(alignment: .leading, spacing: 0) {
            Button { constantsOpen.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.dim)
                        .rotationEffect(.degrees(constantsOpen ? 90 : 0))
                    Text("Constants").font(.system(size: 13, weight: .semibold))
                    Text("\(requirements.count + constants.count)").font(Theme.small).foregroundStyle(Theme.dim)
                    if failed > 0 { Text("\(failed) not met").font(Theme.small).foregroundStyle(Theme.bad) }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("What the design must meet, then the other numbers your code keeps in a let")
            if constantsOpen {
                VStack(spacing: 4) {
                    ForEach(requirements) { requirement in
                        RequirementRow(requirement: requirement)
                            .contentShape(Rectangle())
                            .onTapGesture { workspace.revealCode(requirement.file, line: requirement.line) }
                    }
                    ForEach(constants) { constant in
                        HStack {
                            Text(constant.group.isEmpty ? constant.label : "\(constant.group): \(constant.label)").foregroundStyle(Theme.label).lineLimit(1)
                            Spacer()
                            Text(numberText(constant.value)).monospacedDigit()
                        }
                        .font(Theme.small)
                        .padding(.horizontal, 8).padding(.vertical, 5)
                        .background(Theme.muted, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onTapGesture { workspace.revealCode(constant.file, line: constant.line) }
                        .help("Show it in the code, where it is changed")
                    }
                }
                .padding(.top, 8)
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) } }
    }

    private func sizeRow(_ value: Report.Value) -> some View {
        SizeRow(value: value, current: workspace.values[value.key] ?? value.value, committed: workspace.committed(value),
                tint: workspace.color(ofSize: value.key).map { Color(nsColor: nsColor($0)) }, hovered: workspace.hovered == value.key) { new, done in
            workspace.set(value.key, new, done: done)
        } sliding: { workspace.slide($0) } hover: { workspace.hover($0 ? value.key : nil) } reveal: { workspace.revealCode(ofSize: value.key) }
    }

    // in the report's order, which follows code2cad.json's groups
    private struct Group { let name: String; let values: [Report.Value] }

    private func groups(_ values: [Report.Value]) -> [Group] {
        var order: [String] = []
        var by: [String: [Report.Value]] = [:]
        for value in values {
            if by[value.group] == nil { order.append(value.group) }
            by[value.group, default: []].append(value)
        }
        return order.map { Group(name: $0, values: by[$0]!) }
    }
}

// the title, how the build is going, and what it found
private struct Header: View {
    struct Note: Hashable { let text: String; let bad: Bool }

    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine
    @State private var opening = false

    var body: some View {
        let report = engine.report
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                Text(report.map { $0.title.isEmpty ? workspace.name : $0.title } ?? workspace.name)
                    .font(.system(size: 15, weight: .semibold)).padding(.top, 3).frame(maxWidth: .infinity, alignment: .leading)
                Button { opening.toggle() } label: {
                    HStack(spacing: 6) { WebIcon(shapes: WebIcon.folder, width: 1.4).scaleEffect(14 / 18).frame(width: 14); Text("Open") }
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 9).frame(height: 28)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.input))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).fixedSize().padding(.top, -2)
                .help("Open another folder or a recent project")
                .popover(isPresented: $opening, arrowEdge: .bottom) { OpenMenu(current: workspace.folder) { opening = false } }
                SideButton(workspace: workspace, engine: engine).padding(.top, -4).padding(.leading, -6).padding(.trailing, -8)
            }
            .padding(.bottom, 6)
            status
            let messages = RequirementText.unlisted(workspace.problems, hasFits: report?.clearance != nil).map { Note(text: $0, bad: true) } + (report?.notes ?? []).map { Note(text: $0, bad: false) }
            if !messages.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(messages, id: \.self) { note in
                        Text(note.text).font(Theme.small).foregroundStyle(note.bad ? Theme.bad : Theme.warn)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(note.bad ? Theme.badSoft : Theme.warnSoft, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // a dot: green when built, pulsing yellow while building, red when it failed
    private var status: some View {
        let state = engine.state
        let busy = state?.building != nil || workspace.exporting
        let bad = state?.error != nil || !workspace.problems.isEmpty
        let color = bad ? Theme.bad : busy ? Theme.tint : Theme.good
        return HStack(spacing: 7) {
            Circle().fill(color).frame(width: 7, height: 7)
                .background(Circle().fill(color.opacity(0.18)).frame(width: 13, height: 13))
                .opacity(busy ? 0.6 : 1)
                .animation(busy ? .easeInOut(duration: 0.6).repeatForever() : .default, value: busy)
            Text(statusText).font(Theme.small).foregroundStyle(bad ? Theme.bad : busy ? Theme.accent : Theme.dim)
        }
    }

    private var statusText: String {
        let state = engine.state
        if workspace.exporting { return "Exporting 3MF, STL and STEP files…" }
        switch state?.building {
        case "code"?: return "Compiling your code…"
        case "draft"?: return state?.base == "/preview/last/" ? "Last model shown, building draft…" : "Building draft…"
        case "check"?: return "Checking the exact shapes…"
        case .some: return engine.report?.draft == false && state?.current == true ? "Exact model shown, checking requirements…" : "Draft shown, building the exact model…"
        case nil: break
        }
        guard let report = engine.report else { return state?.error == nil ? "No model yet" : "Build failed" }
        if state?.error != nil { return "Build failed, showing the last good model" }
        if report.draft { return "Draft, not checked" }
        if workspace.problems.isEmpty, !workspace.checks { return "Built (\(Int(report.seconds.rounded())) s)" }
        if report.problems.isEmpty, report.requirements?.contains(where: { $0.status == "unsure" }) == true { return "Quick checks done, a requirement is too close to tell" }
        return report.problems.isEmpty ? "\(report.clearance?.quick == true ? "Quick" : "All") checks passed (\(Int(report.seconds.rounded())) s)" : "Built, but checks failed"
    }
}

// a new project, another folder, or one opened before, with its picture
struct OpenMenu: View {
    let current: URL
    let done: () -> Void
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let recent = Recent.list().filter { $0.standardizedFileURL.path != current.standardizedFileURL.path }
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                row { openWindow(id: "welcome") } label: { HStack(spacing: 8) { WebIcon.plus.foregroundStyle(Theme.dim); Text("New or example…"); Spacer() } }
                row { if let url = Panels.chooseModel() { openWindow(value: url) } } label: {
                    HStack(spacing: 8) { WebIcon(shapes: WebIcon.folder, width: 1.4).foregroundStyle(Theme.dim); Text("Open folder…"); Spacer(); Text("⌘O").foregroundStyle(Theme.dim) }
                }
                if !recent.isEmpty { Text("Recent").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim).padding(.horizontal, 8).padding(.top, 8).padding(.bottom, 2) }
                ForEach(recent, id: \.self) { url in row { openWindow(value: url) } label: { ProjectRow(folder: url) }.help(url.path) }
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.text)
            .padding(6)
        }
        .frame(width: 300).frame(maxHeight: 560).fixedSize(horizontal: false, vertical: true)
        .background(Theme.bg)
    }

    private func row(_ action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
        Button { done(); action() } label: { label().padding(.horizontal, 8).padding(.vertical, 5).frame(minHeight: 32).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

// hides the left panel, and brings it back from the corner of the model, where a dot says that it is building or that something is wrong
private struct SideButton: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine

    var body: some View {
        let name = workspace.showSide ? "Hide left panel" : "Show left panel"
        let bad = engine.state?.error != nil || engine.report?.problems.isEmpty == false
        Button { workspace.showSide.toggle() } label: {
            WebIcon(shapes: #"<path d="M3.5 2.5h9a1.5 1.5 0 0 1 1.5 1.5v8a1.5 1.5 0 0 1-1.5 1.5h-9A1.5 1.5 0 0 1 2 12V4a1.5 1.5 0 0 1 1.5-1.5zM6 2.5v11"/>"#, width: 1.3)
                .foregroundStyle(Theme.dim).frame(width: 32, height: 32)
                .overlay(alignment: .topTrailing) {
                    if !workspace.showSide, bad || engine.state?.building != nil { Circle().fill(bad ? Theme.bad : Theme.tint).frame(width: 7, height: 7).padding(3) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("\(name) (⌥⌘L)").accessibilityLabel(name)
    }
}

// how near the parts come to each other
private struct FitPanel: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine

    var body: some View {
        if let summary = workspace.fitSummary { fit(summary) } else {
            Text("Nothing to compare: the fit is checked between parts.").font(Theme.small).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func fit(_ summary: FitList.Summary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Fit").fontWeight(.semibold)
                Text(summary.text).foregroundStyle(Theme.dim)
                Spacer()
                if engine.report?.clearance?.quick == true {
                    Button(engine.state?.building == "check" ? "Checking…" : "Check") { engine.check() }
                        .controlSize(.small)
                        .disabled(engine.state?.building == "check")
                        .help("The list is from a quick check, right to a few hundredths of a mm. Check measures the exact shapes and draws where they overlap, which can take minutes")
                }
                Text("Keep").foregroundStyle(Theme.dim)
                TextField("", value: Binding(get: { workspace.gap ?? summary.gap }, set: { workspace.gap = max(0, $0) }),
                          format: .number.precision(.fractionLength(0...3)))
                    .textFieldStyle(.plain).multilineTextAlignment(.trailing)
                    .padding(.horizontal, 6).frame(width: 56, height: 24)
                    .background(Theme.bg, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.input))
                Text("mm").foregroundStyle(Theme.dim)
            }
            VStack(spacing: 4) { ForEach(summary.items, id: \.index) { fitRow($0) } }
        }
        .font(Theme.small)
    }

    private func fitRow(_ item: FitList.Item) -> some View {
        let dot: Color = item.kind == "overlap" ? Color(nsColor: nsColor(0xe11d1d)) : item.kind == "close" ? Color(nsColor: nsColor(0xf97316)) : Theme.dim
        let fill: Color = item.kind == "overlap" ? Theme.badSoft : item.kind == "close" ? Theme.warnSoft : Theme.muted
        let picked = item.index == workspace.pickedFit
        return HStack(spacing: 6) {
            Circle().fill(dot).frame(width: 8, height: 8)
            Text(item.key).foregroundStyle(item.kind == "expected" ? Theme.dim : Theme.text)
            Text(item.amount).font(Theme.tiny).foregroundStyle(Theme.dim)
            Spacer()
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(fill, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(picked ? Theme.line : .clear))
        .contentShape(Rectangle())
        .onTapGesture { workspace.pickedFit = picked ? nil : item.index }
        .help(item.title)
    }
}

// under every side of the panel
private struct Footer: View {
    @ObservedObject var workspace: Workspace

    var body: some View {
        HStack(spacing: 8) {
            Button("Rebuild") { workspace.rebuild() }.buttonStyle(WebButton(primary: true)).help("Build these sizes again (⌘R)")
            Button("Reset") { workspace.resetSizes() }.buttonStyle(WebButton()).help("Every size back to the last commit")
            Button { workspace.showSettings.toggle() } label: {
                WebIcon(shapes: #"<circle cx="12" cy="12" r="3"/><path d="M10.3 3h3.4l.5 2.7 1.9 1.1 2.6-.9 1.7 2.9-2.1 1.8v2.2l2.1 1.8-1.7 2.9-2.6-.9-1.9 1.1-.5 2.7h-3.4l-.5-2.7-1.9-1.1-2.6.9-1.7-2.9 2.1-1.8v-2.2L3.6 8.8l1.7-2.9 2.6.9 1.9-1.1z"/>"#, width: 1.6, box: 24)
                    .foregroundStyle(workspace.showSettings ? Theme.text : Theme.dim)
                    .frame(width: 34, height: 30)
                    .background(Theme.bg, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.input))
                    .overlay(alignment: .topTrailing) { if !workspace.live || !workspace.instant { Circle().fill(Color(nsColor: nsColor(0xf97316))).frame(width: 7, height: 7).padding(5) } }  // one of them is off
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Settings").accessibilityLabel("Settings")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(Theme.isGlass ? .clear : Theme.footer)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

private struct Settings: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var names: SizeNames
    @AppStorage("code2cad.theme") private var look = Theme.Look.auto
    @AppStorage("code2cad.timing") private var timing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Rebuild after each change", isOn: $workspace.live).help("Off, a change waits for Rebuild")
            Toggle("Instant preview of sizes and numbers", isOn: Binding(get: { workspace.instant }, set: { workspace.instant = $0; if !$0 { workspace.hideSketch() } }))
                .help("Draws the model on the GPU from its LetCAD code while a slider moves or a number in the code changes, before the exact model is built")
            Toggle("Advanced sizes on the model", isOn: $names.advanced)
                .help("Names the sizes marked `advanced` in the code on the model too, when Variables is on. They are always in the Sizes panel, under Advanced")
            Toggle("Build timing", isOn: $timing).help("How long each step of a build takes, after each change")
            Toggle("Show checks", isOn: $workspace.checks).help("Requirements that aren’t met, and parts that overlap or come too close. Off, they are still checked but not shown")
            HStack {
                Text("Theme").font(Theme.small).foregroundStyle(Theme.label)
                Spacer()
                HStack(spacing: 2) {
                    ForEach(Theme.Look.allCases, id: \.self) { one in
                        Button { look = one; Theme.wear(one) } label: {
                            Text(one.rawValue.capitalized).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 12).frame(height: 28)
                                .foregroundStyle(look == one ? Theme.text : Theme.dim)
                                .background(look == one ? Theme.bg : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(look == one ? .isSelected : [])
                    }
                }
                .padding(2).background(Theme.muted, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .toggleStyle(WebSwitch())
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
        .shadow(color: .black.opacity(0.10), radius: 12, y: 6)
    }
}

// a requirement: what it asks for, and whether the model meets it. Changed in the code, never here
private struct RequirementRow: View {
    let requirement: Report.Requirement

    var body: some View {
        let r = requirement
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(mark).fontWeight(.bold).foregroundStyle(markColor).frame(width: 12)
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(r.group == "Requirements" ? r.label : "\(r.group): \(r.label)").fontWeight(.medium).lineLimit(1)
                    Spacer()
                    Text((r.check == nil ? "" : "≥ ") + RequirementText.mm(r.value)).monospacedDigit()
                }
                if let detail {
                    Text(detail).foregroundStyle(r.status == "failed" ? Theme.bad : Theme.dim).lineLimit(2)
                }
            }
        }
        .font(Theme.small)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(r.status == "failed" ? Theme.badSoft : Theme.muted, in: RoundedRectangle(cornerRadius: 6))
        .help(r.status == "drives" ? "Drives the design: change it in the code" : "Checked in each exact build, on the meshes. Check, in the Fit list, measures the exact shapes")
    }

    private var mark: String {
        switch requirement.status {
        case "met": "✓"
        case "failed": "✗"
        case "unsure": "?"
        case "unchecked": "–"
        default: "•"
        }
    }

    private var markColor: Color {
        switch requirement.status {
        case "met": Theme.good
        case "failed": Theme.bad
        default: Theme.dim
        }
    }

    // worded by StudioCore, as the browser page words it
    private var detail: String? {
        let r = requirement
        return RequirementText.detail(status: r.status, check: r.check, measured: r.measured, note: r.note,
                                      spots: r.spots.map { .init(part: $0.part, other: $0.other, value: $0.value) })
    }
}

// a size: its name, the eye, the number, and a slider, a row of choices or a switch; orange once it differs from the last commit
private struct SizeRow: View {
    let value: Report.Value
    let current: Double
    let committed: Double  // as the last commit had it
    let tint: Color?  // the colour of the layer whose struct declares it
    let hovered: Bool
    let changed: (Double, Bool) -> Void  // the new value, and whether it is the last of a drag
    let sliding: (Bool) -> Void
    let hover: (Bool) -> Void  // over the eye: what it changes is shown in pink
    var reveal: () -> Void = {}  // its line in the code

    private var was: String { value.toggle ? (committed != 0 ? "on" : "off") : name(committed) ?? committed.formatted() }

    // an enum's case, its value being the case's place
    private func name(_ n: Double) -> String? {
        guard let names = value.names, let place = Int(exactly: n), names.indices.contains(place) else { return nil }
        return names[place]
    }

    // too much to say in buttons side by side
    private var isMenu: Bool { value.names.map { $0.count > 4 || $0.joined().count + 3 * $0.count > 30 } ?? false }

    // an Int only takes whole numbers
    private func allowed(_ n: Double) -> Double { value.whole == true ? n.rounded() : n }

    var body: some View {
        let edited = current != committed
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if value.toggle {
                    Toggle("", isOn: Binding(get: { current != 0 }, set: { changed($0 ? 1 : 0, true) }))
                        .toggleStyle(WebSwitch(on: edited ? Theme.warn : Theme.tint)).fixedSize()
                }
                Text(value.label).font(Theme.small).fontWeight(edited ? .semibold : .regular)
                    .foregroundStyle(edited ? Theme.warn : Theme.label).lineLimit(1)
                    .onTapGesture { reveal() }
                    .help("Show it in the code")
                Image(systemName: "eye").font(.system(size: 11))
                    .foregroundStyle(hovered ? Theme.pink : Theme.dim.opacity(0.6))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
                    .onHover { hover($0) }
                    .help("Hover to see in pink what it changes")
                Spacer(minLength: 4)
                Button { changed(committed, true) } label: { Text("×").font(.system(size: 16)).foregroundStyle(Theme.warn).frame(width: 24, height: 24) }
                    .buttonStyle(.plain)
                    .opacity(edited ? 1 : 0)
                    .disabled(!edited)
                    .help("Back to \(was), as in the last commit")
                if !value.toggle, value.names == nil {
                    TextField("", value: Binding(get: { current }, set: { changed(min(max(allowed($0), value.min), value.max), true) }),
                              format: .number.precision(.fractionLength(0...2)))
                        .textFieldStyle(.plain)
                        .font(Theme.small.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, 8)
                        .frame(width: 76, height: 28)
                        .background(edited ? Theme.warnSoft : Theme.bg, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(edited ? Theme.warn.opacity(0.5) : Theme.input))
                }
            }
            if let choices = value.choices, isMenu {
                Picker("", selection: Binding(get: { current }, set: { changed($0, true) })) {
                    ForEach(choices, id: \.self) { Text(name($0) ?? "").tag($0) }
                }
                .labelsHidden()
            } else if let choices = value.choices, !value.toggle {
                // a few choices as buttons side by side, as in the browser
                HStack(spacing: 2) {
                    ForEach(choices, id: \.self) { choice in
                        let on = choice == current
                        Button { changed(choice, true) } label: {
                            Text(name(choice) ?? choice.formatted(.number.precision(.fractionLength(0...2)))).font(Theme.small.monospacedDigit())
                                .fontWeight(on && edited ? .semibold : .regular)
                                .foregroundStyle(on ? (edited ? Theme.warn : Theme.text) : Theme.dim)
                                .frame(maxWidth: .infinity, minHeight: 24)
                                .background(on ? (edited ? Theme.warnSoft : Theme.bg) : .clear, in: RoundedRectangle(cornerRadius: 5))
                                .shadow(color: on ? .black.opacity(0.12) : .clear, radius: 1, y: 1)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Theme.muted, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
            } else if !value.toggle {
                // the last value is built when the slider is let go, see Workspace.slide
                WebSlider(value: Binding(get: { current }, set: { changed(allowed($0), false) }), range: value.min...max(value.max, value.min + 0.001),
                          fill: edited ? Theme.warn : (tint ?? Theme.tint), tick: edited ? committed : nil, editing: sliding)
            }
        }
        .padding(.top, 12)
        .help(edited ? "In the last commit: \(was)" : "As in the last commit")
    }
}

// MARK: - code

// Xcode's Dusk, as the browser's code panel: the files as tabs, then the editor
private struct CodePane: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine
    @ObservedObject var steps: StepsTool
    @ObservedObject var ask: AskTool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(engine.files, id: \.name) { file in
                        let on = workspace.file == file.name && workspace.otherFile == nil && ask.file == nil
                        Button { workspace.revealCode(file.name) } label: {
                            HStack(spacing: 5) {
                                Text(file.name.replacingOccurrences(of: ".swift", with: ""))
                                if workspace.drafts[file.name] != nil { Circle().fill(Color(nsColor: Theme.Code.caret)).frame(width: 5, height: 5) }
                                else if !(file.git?.hunks.isEmpty ?? true) { Circle().fill(Color(nsColor: nsColor(0x3b82f6))).frame(width: 5, height: 5) }
                            }
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(on ? Color.white : Color(nsColor: Theme.Code.dim))
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(on ? Color(nsColor: Theme.Code.tab) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color(nsColor: Theme.Code.bar), in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                if ask.file == nil, let file = workspace.file, workspace.drafts[file] != nil {
                    Button("Revert") { workspace.revert() }.buttonStyle(CodeButton())
                    Button("Save ⌘S") { workspace.save() }.buttonStyle(CodeButton(primary: true))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            if let file = ask.file {
                beside(file.name, ["writing": "being written", "deleted": "to delete"][file.kind] ?? "suggested") { ask.closeFile() }
                Editor(text: .constant(file.text), caret: .constant(0), complete: { _, _ in [] }, names: workspace.colorNames(besides: file.name), editable: false, hunks: file.hunks, follows: file.kind == "writing")
                    .id("ask \(file.name)")
            } else if let other = workspace.otherFile {
                beside(other.path, "read-only") { workspace.closeOtherFile() }
                Editor(text: .constant(other.text), caret: .constant(0), complete: { _, _ in [] }, names: workspace.colorNames(besides: ""), editable: false)
                    .id(other.path)
            } else if let file = workspace.file {
                Editor(text: Binding(get: { workspace.text(file) }, set: { workspace.edit(file, $0) }), caret: $workspace.caret,
                       complete: { text, caret in await workspace.suggestions(file, text, caret) },
                       names: workspace.colorNames(besides: file),
                       hunks: engine.files.first { $0.name == file }?.git?.hunks ?? [],
                       reveal: workspace.reveal.flatMap { $0.file == file ? (token: $0.token, line: $0.line, find: $0.find, quiet: $0.quiet) : nil },
                       marked: steps.marked(in: file))
                    .id(file)
            } else {
                Text("No code yet").foregroundStyle(Color(nsColor: Theme.Code.dim)).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: Theme.Code.bg))
        .environment(\.colorScheme, .dark)
    }

    // a file that isn't the model's to type in
    private func beside(_ name: String, _ note: String, close: @escaping () -> Void) -> some View {
        HStack {
            Text(name).lineLimit(1).truncationMode(.head)
            Spacer()
            Text(note)
            Button("Close", action: close).buttonStyle(CodeButton())
        }
        .font(.system(size: 12)).foregroundStyle(Color(nsColor: Theme.Code.dim))
        .padding(.horizontal, 14).padding(.bottom, 6)
    }
}

private struct CodeButton: ButtonStyle {
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10).frame(height: 26)
            .foregroundStyle(primary ? Color.black : Color.white)
            .background(primary ? Color(nsColor: Theme.Code.caret) : Color(nsColor: Theme.Code.tab), in: RoundedRectangle(cornerRadius: 6))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

// MARK: - files

// the package's folders, models and code, as the browser's tree: a model opens in this window, the model's files in
// the editor, any other file read-only beside them; uncommitted files are marked as git sees them
private struct FileTree: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine
    @State private var folded: Set<String> = []

    var body: some View {
        if let tree = workspace.folders, let top = tree.top { VStack(alignment: .leading, spacing: 0) { folder(top, tree, depth: 0, pictures: count(top) > 1) } }
    }

    private func count(_ f: Folder) -> Int { (f.model ? 1 : 0) + f.children.reduce(0) { $0 + count($1) } }

    // pictures: when there are several models to tell apart
    private func folder(_ f: Folder, _ tree: FolderTree, depth: Int, pictures: Bool) -> AnyView {
        let current = f.path == tree.current
        let closed = folded.contains(f.path) || (!current && !tree.current.hasPrefix(f.path + "/") && depth > 0 && !folded.contains("+" + f.path))
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.dim)
                    .rotationEffect(.degrees(closed ? 0 : 90))
                if f.model, pictures { ModelPicture(folder: URL(fileURLWithPath: f.path), built: current ? engine.builds : 0).padding(.vertical, 2).padding(.trailing, 5) }
                else { Image(systemName: f.model ? "cube" : "folder").font(.system(size: 11)).foregroundStyle(f.model ? Theme.accent : Theme.dim) }
                Text(f.name).font(Theme.small).fontWeight(f.model ? .semibold : .regular).foregroundStyle(current ? Theme.accent : f.model ? Theme.text : Theme.dim).lineLimit(1)
                Spacer()
                gitMark(tree, f.path, folder: true)
            }
            .padding(.leading, CGFloat(depth) * 12).padding(.vertical, 3)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { workspace.switchModel(f) }
            .onTapGesture {
                if closed { folded.remove(f.path); folded.insert("+" + f.path) } else { folded.insert(f.path); folded.remove("+" + f.path) }
            }
            .help(f.model ? (current ? "The model shown" : "Double-click to open this model") : f.path)
            .contextMenu {
                if f.model && !current { MenuButton("Open This Model", WebIcon.cube) { workspace.switchModel(f) } }
                MenuButton("Show in Finder", WebIcon.folder) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f.path)]) }
                MenuButton("Copy Path", WebIcon.copy) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(f.path, forType: .string) }
            }
            if !closed {
                ForEach(f.children, id: \.path) { folder($0, tree, depth: depth + 1, pictures: pictures) }
                ForEach(f.files, id: \.self) { name in file(name, in: f, tree, depth: depth + 1) }
            }
        })
    }

    private func file(_ name: String, in f: Folder, _ tree: FolderTree, depth: Int) -> some View {
        let path = f.path + "/" + name
        let shown = workspace.otherFile?.path == path || (f.path == tree.current || path.hasPrefix(tree.current + "/")) && workspace.otherFile == nil && workspace.file == name
        return HStack(spacing: 5) {
            Image(systemName: name.hasSuffix(".swift") ? "swift" : "doc.text").font(.system(size: 10)).foregroundStyle(name.hasSuffix(".swift") ? Color.orange : Theme.dim)
            Text(name).font(Theme.small).foregroundStyle(shown ? Theme.accent : Theme.dim).lineLimit(1)
            Spacer()
            gitMark(tree, path, folder: false)
        }
        .padding(.leading, CGFloat(depth) * 12 + 13).padding(.vertical, 3).padding(.trailing, 4)
        .background(shown ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture { workspace.openFromTree(path, in: f) }
        .contextMenu {
            MenuButton("Show in Finder", WebIcon.folder) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            MenuButton("Copy Path", WebIcon.copy) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(path, forType: .string) }
        }
    }

    @ViewBuilder private func gitMark(_ tree: FolderTree, _ path: String, folder: Bool) -> some View {
        let changes = tree.changes ?? [:]
        if let letter = changes[path] {
            Text(letter).font(.system(size: 10, weight: .semibold)).foregroundStyle(letter == "D" ? Theme.bad : letter == "M" ? Theme.changed : Theme.good)
                .help(["M": "Changed", "A": "Added", "U": "Not in git yet", "D": "Deleted"][letter] ?? letter)
        } else if folder, changes.keys.contains(where: { $0.hasPrefix(path + "/") }) {
            Circle().fill(Theme.changed).frame(width: 5, height: 5).help("Has uncommitted changes")
        }
    }
}
