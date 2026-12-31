import StudioCore
import SwiftUI

// The left panel's Ask: the words, the answer to look at, and which model is asked
struct AskPanel: View {
    @ObservedObject var ask: AskTool
    @ObservedObject var engine: Engine  // says how the build of a taken answer goes

    var body: some View {
        if let page = ask.page {
            VStack(alignment: .leading, spacing: 10) {
                request(page)
                if let asked = page.asked {
                    Text(asked).padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.muted, in: RoundedRectangle(cornerRadius: 6))
                }
                if let step = page.step { working(step, page) } else { answer(page) }
                AskSetup(ask: ask, page: page)
            }
            .font(Theme.small)
            .textSelection(.enabled)
            .padding(.vertical, 12)
        }
    }

    @ViewBuilder private func request(_ page: AskPage) -> some View {
        let waits = ask.isWorking || ask.isBusy
        TextEditor(text: $ask.words).font(Theme.font).scrollContentBackground(.hidden).frame(height: 84)
            .overlay(alignment: .topLeading) {
                if ask.words.isEmpty {
                    Text("A key cover for a 26 mm key, with a hole for a ring\nMake the walls thicker").font(Theme.font).foregroundStyle(Theme.dim).padding(.leading, 5).allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 5).padding(.vertical, 8)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.input))
            .accessibilityLabel("What to make or change")
        HStack(spacing: 8) {
            Button("Ask") { ask.ask() }.buttonStyle(WebButton(primary: true)).keyboardShortcut(.return, modifiers: .command)
                .disabled(!page.isReady || waits).opacity(!page.isReady || waits ? 0.5 : 1).help("⌘Return")
            if let thinking = page.thinking {
                Picker("How long it thinks", selection: Binding(get: { thinking }, set: { new in Task { _ = await ask.change(.init(provider: page.provider, thinking: new)) } })) {
                    Text("Quick").tag(AskProvider.Thinking.low)
                    Text("Careful").tag(AskProvider.Thinking.medium)
                    Text("Thorough").tag(AskProvider.Thinking.high)
                }
                .labelsHidden().fixedSize().disabled(waits)
                .help("How long it thinks first. More helps with difficult parts, takes minutes and costs more")
            }
        }
        quiet(page.goes)
    }

    @ViewBuilder private func working(_ step: String, _ page: AskPage) -> some View {
        let said = AskPage.writing(page.written ?? ""), words = said.file == nil ? page.written ?? "" : said.words  // the code itself is in the code panel
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("\(step)… \(page.seconds ?? 0) s").monospacedDigit()
        }
        if !words.isEmpty {
            ScrollViewReader { scroll in
                ScrollView { Text(words).font(Theme.tiny).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, alignment: .leading).id(0) }
                    .onChange(of: words) { _ in scroll.scrollTo(0, anchor: .bottom) }
            }
            .frame(maxHeight: 140)
            .fixedSize(horizontal: false, vertical: words.count < 200)
        }
        Button("Stop") { ask.stop() }.buttonStyle(WebButton())
    }

    @ViewBuilder private func answer(_ page: AskPage) -> some View {
        let used = ask.answered, says = ask.problem ?? page.says(used), wrong = page.wrong(used), canUse = used == nil && page.answer?.edits.isEmpty == false
        if !says.isEmpty { Text(says).foregroundStyle(ask.problem ?? page.problem == nil ? Theme.text : Theme.bad).fixedSize(horizontal: false, vertical: true) }
        if used == nil { ForEach(page.answer?.files ?? [], id: \.name) { row($0) } }
        ForEach(wrong, id: \.self) { line in
            Text(line).foregroundStyle(Theme.bad).padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.badSoft, in: RoundedRectangle(cornerRadius: 6)).fixedSize(horizontal: false, vertical: true)
        }
        if page.asked != nil {
            HStack(spacing: 8) {
                let looks = canUse && page.preview?.state == .shown, isShown = ask.suggested != nil
                if looks { Button(isShown ? "Show mine" : "Preview") { ask.turn() }.buttonStyle(WebButton(primary: !isShown)) }
                if canUse { Button("Use this code") { ask.use() }.buttonStyle(WebButton(primary: !looks || isShown)) }
                if used != nil, !wrong.isEmpty { Button("Ask to fix it") { ask.fix() }.buttonStyle(WebButton()) }
                Button("Clear") { ask.stop(clearing: true) }.buttonStyle(WebButton())
            }
            .disabled(ask.isBusy)
        }
        if !page.count.isEmpty { quiet(page.count) }
    }

    private func row(_ file: Asking.File) -> some View {
        Button { ask.show(file) } label: {
            HStack {
                Text(file.name)
                Spacer()
                Text(file.kind == "changed" ? "+\(file.added.count) −\(file.removed)" : file.kind).font(Theme.tiny).foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(ask.file?.name == file.name ? Theme.accentSoft : Theme.muted, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show it beside your files")
    }

    private func quiet(_ text: String) -> some View { Text(text).font(Theme.tiny).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
}

// whose language model, and the key, which goes to the server and nowhere else
private struct AskSetup: View {
    @ObservedObject var ask: AskTool
    let page: AskPage
    @State private var isOpen = false
    @State private var provider = ""
    @State private var model = ""
    @State private var address = ""
    @State private var key = ""
    @State private var names: [String] = []  // what this key can use
    @State private var problem: String?

    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .leading, spacing: 8) {
                line("Provider") { Picker("Provider", selection: $provider) { ForEach(page.providers, id: \.id) { Text($0.name).tag($0.id) } }.labelsHidden() }
                if provider == AskProvider.own { line("Address") { TextField("Address", text: $address) } }
                line("Model") {
                    TextField("Model", text: $model)
                    if !names.isEmpty { Menu("") { ForEach(names, id: \.self) { name in Button(name) { model = name } } }.menuStyle(.borderlessButton).frame(width: 18).accessibilityLabel("Models") }
                }
                line("API key") { SecureField(isSaved ? "Saved" : provider == AskProvider.own ? "Only if it needs one" : "Paste it here", text: $key) }
                HStack(spacing: 4) {
                    Text("The key is kept \(page.keptIn), never in the project.").fixedSize(horizontal: false, vertical: true)
                    if let keys = page.providers.first(where: { $0.id == provider })?.keys.flatMap(URL.init) { Link("Get a key", destination: keys) }
                }
                .font(Theme.tiny).foregroundStyle(Theme.dim)
                if let problem { Text(problem).foregroundStyle(Theme.bad).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 8) {
                    if isSaved { Button("Remove key") { change(.init(provider: provider, key: "")) }.buttonStyle(WebButton()) }
                    Button("Save", action: save).buttonStyle(WebButton(primary: true))
                }
                .disabled(ask.isBusy || ask.isWorking)
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit(save)
            .padding(.top, 8)
        } label: {
            Text(page.chosen).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.dim).lineLimit(1).contentShape(Rectangle()).onTapGesture { isOpen.toggle() }
        }
        .onAppear { (provider, isOpen) = (page.provider, !page.isReady); fill() }
        .onChange(of: provider) { _ in problem = nil; fill() }
        .onChange(of: page.provider) { provider = $0 }
        .onChange(of: isOpen) { open in if open { find() } }
    }

    private var isSaved: Bool { provider == page.provider && page.hasKey }

    private func line(_ name: String, @ViewBuilder _ field: () -> some View) -> some View {
        HStack(spacing: 8) { Text(name).foregroundStyle(Theme.dim).frame(width: 56, alignment: .leading); field() }
    }

    private func fill() {
        guard let one = page.providers.first(where: { $0.id == provider }) else { return }
        (model, address, key, names) = (one.model, one.address, "", [])
        if isOpen { find() }
    }

    private func find() {
        guard names.isEmpty, provider == page.provider, page.isReady else { return }
        Task { names = await ask.models() }
    }

    private func save() {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        change(.init(provider: provider, model: model, address: address, key: key.isEmpty ? nil : key)) {
            if ask.page?.isReady == true { isOpen = false } else { problem = "Paste your key too" }
        }
    }

    private func change(_ what: AskPage.Change, then: @escaping () -> Void = {}) {
        Task {
            problem = await ask.change(what)
            if problem == nil { key = ""; then() }
        }
    }
}
