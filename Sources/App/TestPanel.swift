import AppKit
import StudioCore
import SwiftUI

private typealias Words = SimulationWords

private func color(_ kind: SimulationResult.Verdict) -> Color {
    switch kind {
    case .met: Theme.good
    case .failed, .bad: Theme.bad
    case .unsure: Theme.warn
    case .plain: Theme.dim
    }
}

private func quiet(_ text: String) -> some View { Text(text).font(Theme.tiny).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }

// The left panel's Tests: each on a line with how it came out, and the settings of the open one under it
struct TestPanel: View {
    @ObservedObject var tool: TestTool
    @ObservedObject var engine: Engine  // says when the exact model is there

    var body: some View {
        if let page = tool.page {
            VStack(alignment: .leading, spacing: 8) {
                ForEach([page.error, tool.problem].compactMap { $0 }, id: \.self) { Text($0).foregroundStyle(Theme.bad).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                if (tool.wanted != nil || page.installing != nil) && !page.tools.ready { install(page) }
                ForEach(tool.tests, id: \.id) { test in
                    row(test)
                    if tool.isEditing, test.id == tool.open { TestEditor(tool: tool, page: page, test: test) }
                }
                if tool.tests.isEmpty { quiet("See how far a part bends when something presses or pinches it. Saved in simulation.json, so you can run it again after changing a size.") }
                if !tool.isEditing || tool.test?.presses.isEmpty == false || tool.test == nil {
                    HStack(spacing: 8) {
                        Button("New test") { tool.add() }.buttonStyle(WebButton()).disabled(page.error != nil)
                        if tool.tests.count > 1 {
                            let ready = tool.canRun && tool.tests.contains { tool.lacks($0) == nil }
                            Button("Run all") { tool.run() }.buttonStyle(WebButton()).disabled(!ready).opacity(ready ? 1 : 0.5)
                        }
                    }
                }
            }
            .font(Theme.small)
            .padding(.vertical, 12)
        }
    }

    private func row(_ test: SimulationTest) -> some View {
        let run = tool.running.flatMap { $0.id == test.id ? $0 : nil }, lacks = tool.lacks(test), isOpen = tool.open == test.id, isOld = tool.isOld(test)
        let verdict = tool.outcomes[test.id]?.result.verdict(test, strength: tool.material(of: test.part)?.strength)
        let text = run.map { "\($0.step)…" } ?? (tool.queue.contains(test.id) ? "Waiting" : isOpen && tool.isEditing && lacks != nil ? "" : verdict.map { isOld ? "\($0.text). Changed since, run it again" : $0.text } ?? lacks ?? "Not run yet")
        return HStack(alignment: .top, spacing: 8) {
            Button { tool.choose(test.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(test.title).fontWeight(.medium).lineLimit(1)
                    if !text.isEmpty { Text(text).font(Theme.tiny).foregroundStyle(run == nil && !isOld ? color(verdict?.kind ?? .plain) : Theme.dim).fixedSize(horizontal: false, vertical: true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Click to see or change it")
            if let run {
                Button(run.answers > 0 ? "Stop here" : "Stop") { tool.stopRun() }.buttonStyle(WebButton(height: 26)).fixedSize()
            } else if lacks == nil {
                Button("Run") { tool.run([test.id]) }.buttonStyle(WebButton(primary: true, height: 26)).fixedSize()
                    .disabled(!tool.canRun).opacity(tool.canRun ? 1 : 0.5).help(tool.isExact ? "" : "Ready when the exact model is built")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(isOpen ? Theme.accentSoft : Theme.muted, in: RoundedRectangle(cornerRadius: 6))
    }

    private func install(_ page: SimulationPage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let step = page.installing {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("\(step)…") }
                quiet(tool.wanted == nil ? "It takes a minute or so." : "The test runs by itself after this. It takes a minute or so.")
                if tool.isSlow { quiet("It's taking long. If you use a firewall, such as LuLu or Little Snitch, it may be asking whether micromamba, which fetches CalculiX, may connect. Look for its window.") }
                Button("Stop") { tool.stopInstalling() }.buttonStyle(WebButton())
            } else if let failure = page.installFailure {
                Text("\(page.missing.joined(separator: " and ")) couldn't be installed:")
                Text(failure).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Text("Try again, or paste this in Terminal and press Run after it:").fixedSize(horizontal: false, vertical: true)
                Text(page.install).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Try again") { tool.install() }.buttonStyle(WebButton())
                    Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(page.install, forType: .string) }.buttonStyle(WebButton())
                    Button("Not now") { tool.notNow() }.buttonStyle(WebButton())
                }
            } else {
                Text(page.needs).fixedSize(horizontal: false, vertical: true)
                Text(page.asksToInstall).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("Install and run") { tool.install() }.buttonStyle(WebButton(primary: true))
                    Button("Not now") { tool.notNow() }.buttonStyle(WebButton())
                }
            }
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.tint))
    }
}

// Only what is needed, one question after the other: the part and what happens to it, where, what holds it, and what it is made of
// if the code doesn't say. The rest has a default, and is behind Options
private struct TestEditor: View {
    @ObservedObject var tool: TestTool
    let page: SimulationPage
    let test: SimulationTest

    var body: some View {
        let result = tool.outcomes[test.id]?.result, material = tool.material(of: test.part)
        VStack(alignment: .leading, spacing: 8) {
            line("Part") {
                Picker("Part", selection: Binding(get: { test.part }, set: { part in
                    // the places were on the other part
                    tool.change { ($0.part, $0.held, $0.presses, $0.supports) = (part, [], [], nil); if $0.clear == part { $0.clear = nil } }
                })) { parts(tool.parts, with: test.part) }.labelsHidden()
            }
            ForEach(Array(test.presses.enumerated()), id: \.offset) { i, press in
                place(press.opposite != nil ? "Pinched" : press.at.radius != nil ? "Pushed on a spot" : "Pushed on a face", result?.unclear?.first { $0 == "press \(i)" || $0 == "opposite \(i)" }) { $0.presses.remove(at: i) }
                line(press.opposite == nil ? "Force" : "Each side") { Amount(press.force, unit: "N, \(Words.kilos(press.force))") { force in force.map { force in tool.change { $0.presses[i].force = force } } } }
            }
            ForEach(Array(test.held.enumerated()), id: \.offset) { i, _ in
                place(test.held.count > 1 ? "Held still, face \(i + 1)" : "Held still", result?.unclear?.first { $0 == "held \(i)" }) { $0.held.remove(at: i) }
            }
            if let pick = tool.pick {
                need("\(pick.say).") { Button("Cancel") { tool.stop() }.buttonStyle(WebButton(height: 26)).fixedSize() }
            } else if test.presses.isEmpty {
                load("Pinch", "Squeezed from two sides", .pinch)
                load("Push a spot", "From one side, like a finger", .spot)
                load("Push a face", "From one side, spread over it", .face)
            } else if !test.isBalanced, test.held.isEmpty {
                need("Which face is held still?") { Button("Pick it") { tool.hold() }.buttonStyle(WebButton(height: 26)).fixedSize() }
            }
            if !test.presses.isEmpty {
                if let material {
                    quiet("Made of \(material.name == "Custom" ? "a material of \(Words.digits(material.stiffness)) MPa" : material.name)")
                } else {
                    need("What is the \(partLabel(test.part)) made of?") { MaterialMenu(tool: tool, page: page, part: test.part) }
                }
            }
            // found by the run, and it can't go on without knowing what they are made of
            ForEach((result?.bare ?? []).filter { test.supports?[$0] != .out && tool.material(of: $0) == nil }, id: \.self) { name in
                need("It bends into the \(partLabel(name)). What is that made of?") {
                    MaterialMenu(tool: tool, page: page, part: name)
                    Button("Leave it out") { support(name, .out) }.buttonStyle(WebButton(height: 26)).fixedSize()
                }
            }
            if !test.presses.isEmpty || !test.isUnnamed || !test.inEffect(result).isEmpty { more(result, material) } else if tool.pick == nil { Button("Cancel") { tool.delete() }.buttonStyle(WebButton()) }
        }
        .padding(.leading, 10)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.tint).frame(width: 2) }
    }

    // what has a default. Folded, it still says what was changed
    private func more(_ result: SimulationResult?, _ material: PartMaterial?) -> some View {
        DisclosureGroup(isExpanded: $tool.options) {
            VStack(alignment: .leading, spacing: 8) {
                line("Name") { NameField(name: test.isUnnamed ? "" : test.name, prompt: { var t = test; t.name = ""; return t.title }()) { name in tool.change { $0.name = name.isEmpty ? page.file.freeName : name } } }
                madeOf(test.part, material)
                ForEach(Array(test.presses.enumerated()), id: \.offset) { i, press in
                    let which = test.presses.count > 1 ? " \(i + 1)" : ""
                    if let radius = press.at.radius {
                        line("Spot width\(which)") { Amount(2 * radius, unit: "mm") { width in width.map { width in tool.change { $0.presses[i].at.radius = width / 2; $0.presses[i].opposite?.radius = width / 2 } } } }
                    }
                    if press.opposite == nil {
                        line("Pushed\(which)") {
                            Picker("Direction", selection: Binding(get: { press.direction }, set: { way in tool.change { $0.presses[i].direction = way } })) {
                                ForEach(SimulationTest.directions, id: \.name) { Text($0.name).tag($0.way) }
                            }.labelsHidden()
                        }
                    }
                }
                title("Also")
                HStack(spacing: 6) {
                    Button("+ Pinch") { tool.press(.pinch) }
                    Button("+ Spot") { tool.press(.spot) }
                    Button("+ Face") { tool.press(.face) }
                    Button("+ Held") { tool.hold() }.help("Another face that is held still")
                }
                .buttonStyle(WebButton(height: 26))
                title("Held up by")
                supporters(result)
                title("Passes when")
                line("Moves at most") { Amount(test.limit, unit: "mm", prompt: "any", isOptional: true) { limit in tool.change { $0.limit = limit } } }
                line("Doesn't reach") {
                    Picker("Part it must not reach", selection: Binding(get: { test.clear }, set: { part in tool.change { $0.clear = part } })) {
                        Text("no rule").tag(String?.none)
                        ForEach(names(tool.parts.filter { $0 != test.part }, with: test.clear), id: \.self) { Text(label($0)).tag(String?.some($0)) }
                    }.labelsHidden()
                }
                HStack(spacing: 8) {
                    Button("Duplicate") { tool.duplicate() }
                    Button("Delete") { tool.delete() }
                }
                .buttonStyle(WebButton())
            }
            .padding(.top, 8)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text("Options").fontWeight(.medium)
                let set = test.inEffect(result)
                if !set.isEmpty { quiet(set.joined(separator: ", ")) }
            }
            .contentShape(Rectangle()).onTapGesture { tool.options.toggle() }
        }
    }

    // The other parts that hold the tested one. The ones it bends into are found by the run; here each can be glued or left out
    @ViewBuilder private func supporters(_ result: SimulationResult?) -> some View {
        let found = (result?.supports.map(\.part) ?? []) + (result?.bare ?? []), all = found + (test.supports ?? [:]).keys.sorted().filter { !found.contains($0) }
        let rest = tool.parts.filter { $0 != test.part && !all.contains($0) }
        ForEach(all, id: \.self) { name in
            let isOut = test.supports?[name] == .out
            line(label(name)) {
                Picker("How the \(partLabel(name)) holds it", selection: Binding(get: { test.supports?[name] }, set: { support(name, $0) })) {
                    Text("Loose").tag(SimulationSupport?.none)
                    Text("Glued").tag(SimulationSupport?.some(.glued))
                    Text("Left out").tag(SimulationSupport?.some(.out))
                }.labelsHidden()
            }
            if !isOut {
                madeOf(name, tool.material(of: name))
                if tool.material(of: name) == nil { Text("It is in the way: say what it is made of, or leave it out").font(Theme.tiny).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
            }
        }
        if all.isEmpty { quiet(result != nil && result?.error == nil ? "It doesn't bend into any other part" : "Parts it bends into are found when the test runs") }
        if !rest.isEmpty { Menu("+ Glued part") { ForEach(rest, id: \.self) { name in Button(label(name)) { support(name, .glued) } } }.fixedSize() }
    }

    private func support(_ name: String, _ how: SimulationSupport?) {
        tool.change {
            var all = $0.supports ?? [:]
            all[name] = how
            $0.supports = all.isEmpty ? nil : all
        }
    }

    @ViewBuilder private func madeOf(_ part: String, _ material: PartMaterial?) -> some View {
        line("Made of") { MaterialMenu(tool: tool, page: page, part: part) }
        if let material, page.preset(material) == nil {
            line("Stiffness") { Amount(material.stiffness, unit: "MPa") { stiffness in stiffness.map { var new = material; new.stiffness = $0; tool.make(part, of: new) } } }
            line("Breaks at") { Amount(material.strength, unit: "MPa", prompt: "not known", isOptional: true) { var new = material; new.strength = $0; tool.make(part, of: new) } }
        }
    }

    // MARK: - its pieces

    private func names(_ all: [String], with one: String?) -> [String] { one.map { all.contains($0) ? all : [$0] + all } ?? all }
    private func label(_ part: String) -> String { tool.parts.contains(part) ? partLabel(part) : "\(partLabel(part)) (not in the model)" }
    private func parts(_ all: [String], with one: String) -> some View { ForEach(names(all, with: one), id: \.self) { Text(label($0)).tag($0) } }
    private func title(_ text: String) -> some View { Text(text).font(Theme.tiny).fontWeight(.semibold).foregroundStyle(Theme.dim).padding(.top, 4) }

    private func line(_ name: String, @ViewBuilder _ field: () -> some View) -> some View {
        HStack(spacing: 8) { Text(name).foregroundStyle(Theme.dim).lineLimit(1).frame(width: 92, alignment: .leading); field(); Spacer(minLength: 0) }
    }

    private func place(_ name: String, _ unclear: String?, _ remove: @escaping (inout SimulationTest) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(name).fontWeight(.medium)
            Spacer()
            if let unclear { Button("Pick again") { tool.pickAgain(unclear) }.buttonStyle(WebButton(height: 24)).fixedSize().help("It can't be found on the part as it is now") }
            Button { tool.change { remove(&$0) } } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                .buttonStyle(.plain).foregroundStyle(Theme.dim).help("Remove")
        }
    }

    private func need(_ text: String, @ViewBuilder _ answer: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) { Text(text).fixedSize(horizontal: false, vertical: true); HStack(spacing: 8) { answer() } }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 6))
    }

    private func load(_ name: String, _ says: String, _ kind: TestTool.Load) -> some View {
        Button { tool.press(kind) } label: {
            VStack(alignment: .leading, spacing: 1) { Text(name).fontWeight(.medium); quiet(says) }
                .padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.input)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// the ready materials, and one's own
private struct MaterialMenu: View {
    let tool: TestTool, page: SimulationPage, part: String

    var body: some View {
        let now = tool.material(of: part), ready = page.preset(now)
        Menu(now.map { $0.name == "Custom" ? "\(Words.digits($0.stiffness)) MPa" : $0.name } ?? "Choose…") {
            ForEach(page.presets, id: \.code) { preset in Button(preset.name) { tool.make(part, of: preset) } }
            if now == nil || ready != nil { Button("Other…") { tool.makeOwn(part) } }
        }
        .fixedSize()
        .accessibilityLabel("What the \(partLabel(part)) is made of")
    }
}

// a number that counts once it is typed whole; what can't be is put back
private struct Amount: View {
    let value: Double?, unit: String, prompt: String, isOptional: Bool, set: (Double?) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    init(_ value: Double?, unit: String, prompt: String = "", isOptional: Bool = false, set: @escaping (Double?) -> Void) {
        (self.value, self.unit, self.prompt, self.isOptional, self.set) = (value, unit, prompt, isOptional, set)
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField(prompt, text: $text).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 78).focused($typing).onSubmit(take)
            Text(unit).font(Theme.tiny).foregroundStyle(Theme.dim).lineLimit(1)
        }
        .onAppear { fill() }
        .onChange(of: value) { _ in fill() }
        .onChange(of: typing) { if !$0 { take() } }
    }

    private func fill() { text = value.map { Words.digits($0, 3) } ?? "" }

    private func take() {
        let typed = text.trimmingCharacters(in: .whitespaces), number = Double(typed.replacingOccurrences(of: ",", with: "."))
        guard typed != value.map({ Words.digits($0, 3) }) ?? "" else { return }
        if typed.isEmpty, isOptional { set(nil) } else if let number, number > 0, number.isFinite { set(number) } else { fill() }
    }
}

private struct NameField: View {
    let name: String, prompt: String, set: (String) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        TextField(prompt, text: $text).textFieldStyle(.roundedBorder).focused($typing).onSubmit(take)
            .onAppear { text = name }
            .onChange(of: name) { text = $0 }
            .onChange(of: typing) { if !$0 { take() } }
    }

    private func take() { let typed = text.trimmingCharacters(in: .whitespaces); if typed != name { set(typed) } }
}

// how it came out, over the model that is drawn bent
struct TestCard: View {
    @ObservedObject var tool: TestTool

    var body: some View {
        if let bent = tool.bent, let test = tool.tests.first(where: { $0.id == bent.drawing.id }) {
            ViewThatFits(in: .vertical) {
                card(bent, test)
                ScrollView { card(bent, test) }
            }
            .frame(width: 304, alignment: .leading)
            .panel()
        }
    }

    private func card(_ bent: TestTool.Bent, _ test: SimulationTest) -> some View {
        let r = bent.result, drawing = bent.drawing, before = tool.outcomes[test.id]?.before, material = tool.material(of: test.part), strength = material?.strength
        let verdict = r.verdict(test, strength: strength), run = tool.running.flatMap { $0.id == test.id ? $0 : nil }, sure = r.sureness(isRunning: run != nil), most = r.most?.value ?? 0
        func was(_ value: Double?) -> String { value.map { " (was \(Words.mm($0)))" } ?? "" }
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(test.title).fontWeight(.semibold).lineLimit(1)
                if tool.isOld(test) { Text("before the last change").font(Theme.tiny).foregroundStyle(Theme.warn).lineLimit(1) }
                Spacer(minLength: 0)
                Button { tool.hideResult() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.dim).help("Close (Esc)")
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if verdict.kind == .met || verdict.kind == .failed { Image(systemName: verdict.kind == .met ? "checkmark" : "xmark").foregroundStyle(color(verdict.kind)) }
                Text(verdict.text).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(sure.text).foregroundStyle(color(sure.kind)).fixedSize(horizontal: false, vertical: true)
                    if let run, r.settled == nil { quiet("\(run.step)…") }
                }
                Spacer(minLength: 0)
                if run != nil, r.settled == nil { Button("Stop here") { tool.stopRun() }.buttonStyle(WebButton(height: 26)).fixedSize().help("Keep this answer") }
            }
            .font(Theme.tiny)
            HStack { Text("Bend").foregroundStyle(Theme.label); Spacer(); Text(Words.mm(most * drawing.share)).fontWeight(.medium).monospacedDigit() }
            WebSlider(value: Binding(get: { drawing.share }, set: { tool.drawing?.share = $0 }), range: 0...1).accessibilityLabel("How much of the bend is drawn")
            segments([1.0, 2, 4, 8].map { ("\(Int($0))×", $0) }, drawing.times) { tool.drawing?.times = $0 }
            Text(drawing.times > 1 ? "Drawn \(Int(drawing.times))× larger than it really bends" : "Drawn at its real size").font(Theme.tiny).foregroundStyle(drawing.times > 1 ? Theme.warn : Theme.dim)
            segments([("Movement", .moves), ("Stress", TestTool.Drawing.By.stress)], drawing.by) { tool.drawing?.by = $0 }
            HStack(spacing: 8) {
                Text("0")
                LinearGradient(colors: BentPart.ramp.map { Color(nsColor: nsColor($0)) }, startPoint: .leading, endPoint: .trailing).frame(height: 8).clipShape(Capsule())
                Text(drawing.by == .moves ? Words.mm(bent.top) : Words.mpa(bent.top)).fixedSize()
            }
            .font(Theme.tiny).foregroundStyle(Theme.dim)
            VStack(alignment: .leading, spacing: 5) {
                if let squeeze = r.squeeze { row("Sides come closer by", Words.mm(squeeze) + was(before?.squeeze)) }
                row("Moves furthest", Words.mm(most) + was(before?.most?.value)).help("At the white dot")
                if let worst = r.worst {
                    row("Highest stress", Words.mpa(worst.value, of: strength)).help("Away from what is held or pressed." + (strength.map { " \(material!.name) takes about \(Words.digits($0)) MPa" } ?? ""))
                }
                ForEach(r.supports, id: \.part) { s in
                    VStack(alignment: .leading, spacing: 1) {
                        row(partLabel(s.part), Words.newtons(s.force))
                        quiet((["Squashed by \(Words.mm(s.squash))"] + (s.worst.map { ["stress \(Words.mpa($0.value, of: s.strength))"] } ?? [])).joined(separator: ", "))
                    }
                    .help("What it takes of the load, how much closer its pushed sides come, and its highest stress")
                }
            }
            ForEach(r.notes, id: \.self) { Text($0).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true) }
            quiet("Good for comparing sizes, rough for when it breaks\((r.worst?.value ?? 0) > strength ?? .infinity ? "" : ": a printed part is weaker across its layers"). \(r.elements) pieces, \(Words.digits(r.seconds, 0)) s.")
        }
        .font(Theme.small)
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(name).foregroundStyle(Theme.label); Spacer(); Text(value).fontWeight(.medium).multilineTextAlignment(.trailing) }
    }

    private func segments<T: Equatable>(_ all: [(String, T)], _ now: T, _ choose: @escaping (T) -> Void) -> some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.0) { name, value in
                Button { choose(value) } label: {
                    Text(name).font(Theme.tiny).frame(maxWidth: .infinity, minHeight: 22).foregroundStyle(now == value ? Theme.text : Theme.dim)
                        .background(now == value ? Theme.bg : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(now == value ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.muted, in: RoundedRectangle(cornerRadius: 8))
    }
}

// what to click, along the bottom of the model
struct TestBar: View {
    @ObservedObject var tool: TestTool

    var body: some View {
        if tool.isOn {
            HStack(spacing: 10) {
                Text(tool.note).font(Theme.small).fixedSize(horizontal: false, vertical: true)
                Button("Cancel") { tool.stop() }.buttonStyle(WebButton(height: 26)).fixedSize()
            }
            .padding(.leading, 14).padding(.trailing, 5).padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.tint))
            .frame(maxWidth: 560)
        }
    }
}
