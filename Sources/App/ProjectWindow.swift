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
                ModelView(report: engine.report, meshes: engine.meshes, hidden: workspace.hidden, selected: workspace.selected,
                          resetToken: workspace.resetToken)
                overlay
                StatusBar(workspace: workspace, engine: engine)
            }
            .frame(minWidth: 360)
            if workspace.showCode {
                CodePane(workspace: workspace, engine: engine)
                    .frame(minWidth: 320, idealWidth: 440)
            }
        }
        .onChange(of: engine.report?.id) { _ in workspace.reportChanged() }
        .onChange(of: engine.files.map(\.name)) { _ in workspace.reportChanged() }
        .toolbar {
            ToolbarItemGroup {
                Button { workspace.rebuild() } label: { Label("Rebuild", systemImage: "arrow.clockwise") }
                    .help("Build these sizes again (⌘R)")
                Button { workspace.resetCamera() } label: { Label("Fit", systemImage: "scope") }
                    .help("Show the whole model (⌘0)")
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
                Section("Requirements") {
                    ForEach(requirements) { RequirementRow(requirement: $0) }
                }
            }
            ForEach(groups(report?.values ?? []), id: \.name) { group in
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
        SizeRow(value: value, current: workspace.values[value.key] ?? value.value) { new, done in
            workspace.set(value.key, new, done: done)
        } sliding: { workspace.slide($0) }
    }

    private func partRow(_ part: Report.Part, _ report: Report) -> some View {
        let hidden = workspace.hidden.contains(part.name)
        return HStack(spacing: 8) {
            Circle().fill(Color(nsColor: partColor(part, report))).frame(width: 10, height: 10)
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
            Button("Show Only This") { workspace.hidden = Set((report.parts + report.references).map(\.name)).subtracting([part.name]) }
            Button("Show All") { workspace.hidden = [] }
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

    private var detail: String? {
        let r = requirement
        switch r.status {
        case "drives": return nil
        case "unchecked": return "Checked when the exact model is built"
        case "failed":
            guard let s = r.spots.first else { return r.note ?? "Not met" }
            let more = r.spots.count > 1 ? ", and \(r.spots.count - 1) more" : ""
            return (s.other.map { "\(s.part) / \($0) \(mm(s.value)) apart" } ?? "\(s.part) \(mm(s.value)) thick") + more
        default:
            return r.measured.map { (r.check == "wall" ? "Thinnest " : "Nearest ") + mm($0) }
        }
    }

    private func mm(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...2))) + " mm" }
}

// a size: a slider, the choices it allows, or a switch
private struct SizeRow: View {
    let value: Report.Value
    let current: Double
    let changed: (Double, Bool) -> Void  // the new value, and whether it is the last of a drag
    let sliding: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if value.toggle {
                Toggle(value.label, isOn: Binding(get: { current != 0 }, set: { changed($0 ? 1 : 0, true) }))
            } else {
                HStack {
                    Text(value.label).lineLimit(1)
                    Spacer()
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
                }
            }
        }
        .padding(.vertical, 2)
        .help(current == value.standard ? "As in the code" : "In the code: \(value.standard.formatted())")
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
                Editor(text: Binding(get: { workspace.text(file) }, set: { workspace.edit(file, $0) }), words: engine.shapesWords)
                    .id(file)
            } else {
                Text("No code yet").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
