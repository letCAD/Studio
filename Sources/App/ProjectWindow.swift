import Code2CADCore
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
            } else if !workspace.choices.isEmpty {
                ChooseModel(workspace: workspace)
            } else if let problem = workspace.problem {
                Message(title: "Nothing to open", text: problem, symbol: "questionmark.folder")
            } else {
                ProgressView("Reading the package…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .navigationTitle(workspace.name)
        .navigationSubtitle(workspace.unsaved ? "Edited" : "")
        .focusedSceneValue(\.workspace, workspace)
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
                    Label(model.name, systemImage: "cube").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 3)
            }
        }
        .padding(24)
        .frame(maxWidth: 560, maxHeight: .infinity)
    }
}

private struct ModelScreen: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine

    var body: some View {
        HSplitView {
            Sidebar(workspace: workspace, engine: engine)
                .frame(minWidth: 230, idealWidth: 270, maxWidth: 380)
            ZStack(alignment: .bottom) {
                ModelView(report: engine.report, meshes: engine.meshes, colors: partColors, hidden: workspace.hidden, selected: workspace.selected,
                          resetToken: workspace.resetToken, cut: workspace.cutAxis.map { Cut(axis: $0, at: workspace.cutAt, flipped: workspace.cutFlipped) },
                          overlays: overlays, fitMeshes: engine.fitMeshes,
                          changeMeshes: Dictionary(workspace.changes.map { ($0.name, $0.mesh) }, uniquingKeysWith: { a, _ in a }),
                          sketch: workspace.instant ? workspace.sketch : nil) { part, point, reach, option, shift in
                    if option, let part { workspace.pick(part: part, point: point, reach: reach, adding: shift) } else { workspace.selected = part }
                }
                overlay
                VStack(alignment: .leading, spacing: 6) {
                    if workspace.cutAxis != nil { CutBar(workspace: workspace) }
                    StatusBar(workspace: workspace, engine: engine)
                }
            }
            .frame(minWidth: 360)
            if workspace.showCode {
                CodePane(workspace: workspace, engine: engine)
                    .frame(minWidth: 320, idealWidth: 440)
            }
        }
        .onChange(of: engine.report?.id) { _ in workspace.reportChanged() }
        .onChange(of: engine.files) { _ in workspace.reportChanged() }
        .onChange(of: engine.state?.colors ?? []) { _ in workspace.refreshShared() }
        .onExitCommand { workspace.clearPick() }
        .toolbar {
            ToolbarItemGroup {
                Button { workspace.rebuild() } label: { Label("Rebuild", systemImage: "arrow.clockwise") }
                    .help("Build these sizes again (⌘R)")
                Button { workspace.resetCamera() } label: { Label("Fit", systemImage: "scope") }
                    .help("Show the whole model (⌘0)")
                Picker("Cut", selection: $workspace.cutAxis) {
                    Text("No cut").tag(Int?.none)
                    Text("Cut X").tag(Int?.some(0))
                    Text("Cut Y").tag(Int?.some(1))
                    Text("Cut Z").tag(Int?.some(2))
                }
                .help("A section cut through the model")
                Toggle(isOn: $workspace.instant) { Label("Instant preview", systemImage: "bolt") }
                    .help("While a slider moves, draw the model on the GPU from its Shapes code, before the draft is built")
                Button { workspace.exportAll() } label: { Label("Export", systemImage: "square.and.arrow.up") }
                    .help("Export every part as STL and STEP (⌘E)")
                    .disabled(workspace.exporting)
                Button { workspace.openInBrowser() } label: { Label("Browser", systemImage: "safari") }
                    .help("Open this model in the browser viewer too")
                    .disabled(engine.url == nil)
                Button { workspace.showCode.toggle() } label: { Label("Code", systemImage: "sidebar.right") }
                    .help("Show or hide the code (⌥⌘0)")
            }
        }
    }

    private var partColors: [String: Int] {
        guard let report = engine.report else { return [:] }
        return Dictionary((report.parts + report.references).map { ($0.name, workspace.color(of: $0)) }, uniquingKeysWith: { a, _ in a })
    }

    private var overlays: Overlays {
        var o = Overlays()
        if workspace.showFit, let summary = workspace.fitSummary, let fits = engine.report?.clearance?.fits {
            o.fits = summary.items.compactMap { item in item.index < fits.count ? (item, fits[item.index]) : nil }
        }
        o.pickedFit = workspace.pickedFit
        o.changes = workspace.changes.map(\.name)
        o.edges = workspace.pickedEdges
        return o
    }

    // while there is no model to show yet
    @ViewBuilder private var overlay: some View {
        if engine.report == nil {
            switch engine.phase {
            case .failed(let text):
                Message(title: "Could not open the model", text: text, symbol: "exclamationmark.triangle", log: engine.log)
            case .compiling, .starting:
                ProgressView("Compiling \(engine.project.lastPathComponent)… (a minute or two the first time)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .running:
                ProgressView(engine.state?.error == nil ? "Building the model…" : "").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct StatusBar: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine

    var body: some View {
        let state = engine.state
        let report = engine.report
        VStack(alignment: .leading, spacing: 4) {
            if let error = state?.error {
                Text(error).foregroundStyle(.red).textSelection(.enabled).lineLimit(4)
            }
            ForEach(report?.problems ?? [], id: \.self) { Text($0).foregroundStyle(.red).lineLimit(2) }
            ForEach(report?.notes ?? [], id: \.self) { Text($0).foregroundStyle(.secondary).lineLimit(2) }
            if let note = workspace.pickNote { Text(note.text).foregroundStyle(note.good ? Color.primary : Color.red).lineLimit(3) }
            if let note = workspace.changeNote, let label = report?.values.first(where: { $0.key == workspace.hovered })?.label {
                Text("\(label): \(note)").foregroundStyle(.pink)
            }
            if let sketch = workspace.sketch, workspace.instant {
                let issues = Array(Set(sketch.tree.issues ?? [])).sorted()
                Text("Instant preview: approximate, the exact model is on its way" + (issues.isEmpty ? "" : " (\(issues.count) not exact)"))
                    .foregroundStyle(.orange)
                    .help((["Drawn on the GPU from the Shapes code, before OpenCascade builds it. Rounding, hollowing and cuts are close; edges are not drawn."] + issues).joined(separator: "\n"))
            }
            HStack(spacing: 6) {
                if state?.building != nil || workspace.exporting { ProgressView().controlSize(.small) }
                Text(status(state, report))
            }
            .foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding(10)
        .opacity(engine.report == nil && state?.error == nil ? 0 : 1)
    }

    private func status(_ state: EngineState?, _ report: Report?) -> String {
        if workspace.exporting { return "Exporting STL and STEP files…" }
        switch state?.building {
        case "code"?: return "Compiling your code…"
        case "draft"?: return "Building draft…"
        case .some: return "Draft shown, building the exact model…"
        case nil: break
        }
        guard let report else { return state?.error == nil ? "No model yet" : "Build failed" }
        if state?.error != nil { return "Build failed, showing the last good model" }
        if report.draft { return "Draft, not checked" }
        return report.problems.isEmpty ? "All checks passed (\(Int(report.seconds.rounded())) s)" : "Built, but checks failed"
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

// MARK: - sizes and parts

private struct Sidebar: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine

    var body: some View {
        let report = engine.report
        List(selection: $workspace.selected) {
            if let requirements = report?.requirements, !requirements.isEmpty {
                Section {
                    ForEach(requirements) { RequirementRow(requirement: $0) }
                } header: {
                    HStack { Text("Requirements"); Spacer(); Text(RequirementText.summary(requirements.map { ($0.status, $0.check) })).foregroundStyle(.secondary) }
                }
            }
            if let isolated = workspace.isolated, let keys = workspace.reads[isolated], let all = report?.values.count {
                HStack {
                    Text(workspace.allSizes ? "All sizes, \(isolated) alone" : "Sizes \(isolated) uses: \(keys.count) of \(all)").font(.caption)
                    Spacer()
                    Button(workspace.allSizes ? "Only \(isolated)'s" : "Show all") { workspace.allSizes.toggle() }.buttonStyle(.link).font(.caption)
                }
            }
            if let summary = workspace.fitSummary {
                Section {
                    ForEach(workspace.showFit ? summary.items : [], id: \.index) { item in fitRow(item) }
                    HStack {
                        Text("Gap").font(.caption)
                        TextField("", value: Binding(get: { workspace.gap ?? summary.gap }, set: { workspace.gap = max(0, $0) }),
                                  format: .number.precision(.fractionLength(0...3)))
                            .frame(width: 60).textFieldStyle(.roundedBorder).controlSize(.small)
                        Text("mm").font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    HStack {
                        Text("Fit"); Spacer(); Text(summary.text).foregroundStyle(.secondary)
                        Toggle("", isOn: $workspace.showFit).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                    }
                }
            }
            ForEach(groups((report?.values ?? []).filter { workspace.listed($0.key) }), id: \.name) { group in
                Section(group.name) {
                    ForEach(group.values.filter { $0.advanced != true }) { sizeRow($0) }
                    let advanced = group.values.filter { $0.advanced == true }
                    if !advanced.isEmpty {
                        DisclosureGroup("Advanced") {
                            ForEach(advanced) { sizeRow($0) }
                        }
                    }
                }
            }
            if let report, !report.parts.isEmpty {
                Section("Parts") {
                    ForEach(report.parts) { part in partRow(part, report) }
                }
            }
            if let report, !report.references.isEmpty {
                Section("Bought parts") {
                    ForEach(report.references) { part in partRow(part, report) }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func sizeRow(_ value: Report.Value) -> some View {
        SizeRow(value: value, current: workspace.values[value.key] ?? value.value, committed: workspace.committed(value),
                tint: workspace.color(ofSize: value.key).map { Color(nsColor: nsColor($0)) }) { new, done in
            workspace.set(value.key, new, done: done)
        } sliding: { workspace.slide($0) } hover: { workspace.hover($0 ? value.key : nil) }
    }

    private func fitRow(_ item: FitList.Item) -> some View {
        let colors: [String: Color] = ["overlap": .red, "close": .orange, "expected": .gray]
        return HStack {
            Circle().fill(colors[item.kind] ?? .red).frame(width: 8, height: 8)
            Text(item.key).fontWeight(item.index == workspace.pickedFit ? .semibold : .regular)
            Spacer()
            Text(item.amount).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { workspace.pickedFit = workspace.pickedFit == item.index ? nil : item.index }
        .help(item.title)
    }

    private func partRow(_ part: Report.Part, _ report: Report) -> some View {
        let hidden = workspace.hidden.contains(part.name)
        return HStack(spacing: 8) {
            Circle().fill(Color(nsColor: nsColor(workspace.color(of: part)))).frame(width: 10, height: 10)
            Text(part.name.replacingOccurrences(of: "_", with: " ")).foregroundStyle(hidden ? .secondary : .primary)
            Spacer()
            Button {
                if hidden { workspace.hidden.remove(part.name) } else { workspace.hidden.insert(part.name) }
            } label: {
                Image(systemName: hidden ? "eye.slash" : "eye")
            }
            .buttonStyle(.borderless)
            .help(hidden ? "Show" : "Hide")
        }
        .tag(part.name)
        .contextMenu {
            Button("Show Only This") {
                workspace.hidden = Set((report.parts + report.references).map(\.name)).subtracting([part.name])
                workspace.isolated = part.layer
            }
            Button("Show Only \(part.layer)") {
                workspace.hidden = Set((report.parts + report.references).filter { $0.layer != part.layer }.map(\.name))
                workspace.isolated = part.layer
            }
            Button("Show All") { workspace.hidden = []; workspace.isolated = nil }
            Divider()
            Button("Export STL…") { workspace.export(part, step: false) }.disabled(report.draft)
            Button("Export STEP…") { workspace.export(part, step: true) }.disabled(report.draft)
        }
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

// a requirement: what it asks for, and whether the model meets it. Changed in the code, never here
private struct RequirementRow: View {
    let requirement: Report.Requirement

    var body: some View {
        let r = requirement
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(r.group == "Requirements" ? r.label : "\(r.group): \(r.label)").lineLimit(1)
                    Spacer()
                    Text((r.check == nil ? "" : "≥ ") + mm(r.value)).monospacedDigit().foregroundStyle(.secondary)
                }
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(r.status == "failed" ? .red : .secondary).lineLimit(2)
                }
            }
        }
        .help(r.status == "drives" ? "Drives the design: change it in the code" : "Checked in each exact build")
    }

    private var symbol: String {
        switch requirement.status {
        case "met": "checkmark.circle.fill"
        case "failed": "xmark.circle.fill"
        case "unchecked": "minus.circle"
        default: "circle.fill"
        }
    }

    private var color: Color {
        switch requirement.status {
        case "met": .green
        case "failed": .red
        default: .secondary
        }
    }

    // worded by Code2CADCore, as the browser page words it
    private var detail: String? {
        let r = requirement
        return RequirementText.detail(status: r.status, check: r.check, measured: r.measured, note: r.note,
                                      spots: r.spots.map { .init(part: $0.part, other: $0.other, value: $0.value) })
    }

    private func mm(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) + " mm" }
}

// a size: a slider, the choices it allows, or a switch
private struct SizeRow: View {
    let value: Report.Value
    let current: Double
    let committed: Double  // as the last commit had it
    let tint: Color?  // the colour of the layer whose struct declares it
    let changed: (Double, Bool) -> Void  // the new value, and whether it is the last of a drag
    let sliding: (Bool) -> Void
    let hover: (Bool) -> Void  // over the eye: what it changes is shown in pink

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if value.toggle {
                Toggle(value.label, isOn: Binding(get: { current != 0 }, set: { changed($0 ? 1 : 0, true) }))
            } else {
                HStack(spacing: 4) {
                    Text(value.label).lineLimit(1)
                    Image(systemName: "eye").font(.caption2).foregroundStyle(.secondary)
                        .onHover { hover($0) }
                        .help("Hover to see in pink what it changes")
                    Spacer()
                    if current != committed {
                        Button { changed(committed, true) } label: { Image(systemName: "arrow.uturn.backward").font(.caption2) }
                            .buttonStyle(.borderless)
                            .help("Back to \(committed.formatted()), as in the last commit")
                    }
                    TextField("", value: Binding(get: { current }, set: { changed(min(max($0, value.min), value.max), true) }),
                              format: .number.precision(.fractionLength(0...2)))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 64)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                }
                if let choices = value.choices {
                    Picker(value.label, selection: Binding(get: { current }, set: { changed($0, true) })) {
                        ForEach(choices, id: \.self) { Text($0.formatted(.number.precision(.fractionLength(0...2)))).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                } else {
                    // the last value is built when the slider is let go, see Workspace.slide
                    Slider(value: Binding(get: { current }, set: { changed($0, false) }), in: value.min...max(value.max, value.min + 0.001),
                           onEditingChanged: { sliding($0) })
                    .controlSize(.small)
                    .tint(tint)
                }
            }
        }
        .padding(.vertical, 2)
        .help(current == committed ? "As in the last commit" : "In the last commit: \(committed.formatted())")
    }
}

// MARK: - code

private struct CodePane: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var engine: Engine

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("File", selection: $workspace.file) {
                    ForEach(engine.files, id: \.name) { file in
                        Text(file.name + (workspace.drafts[file.name] == nil ? "" : " •")).tag(Optional(file.name))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 240)
                Spacer()
                if let file = workspace.file, workspace.drafts[file] != nil {
                    Button("Revert") { workspace.revert() }
                }
                Button("Save") { workspace.save() }
                    .disabled(!workspace.unsaved)
                    .help("Save, compile and rebuild (⌘S)")
            }
            .padding(8)
            Divider()
            if let file = workspace.file {
                Editor(text: Binding(get: { workspace.text(file) }, set: { workspace.edit(file, $0) }), caret: $workspace.caret,
                       complete: { text, caret in Completion.suggest(text, caret: caret, texts: [text] + engine.files.filter { $0.name != file }.map(\.text), symbols: engine.symbols) })
                    .id(file)
            } else {
                Text("No code yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// the section cut's position, and which side is kept
private struct CutBar: View {
    @ObservedObject var workspace: Workspace

    var body: some View {
        HStack {
            Text("Cut \(["X", "Y", "Z"][workspace.cutAxis ?? 0])").font(.callout)
            Slider(value: $workspace.cutAt, in: 0...1).frame(width: 180).controlSize(.small)
            Button { workspace.cutFlipped.toggle() } label: { Image(systemName: "arrow.left.arrow.right") }
                .buttonStyle(.borderless).help("Show the other side")
            Button { workspace.cutAxis = nil } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.borderless).help("No cut")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 10)
    }
}
