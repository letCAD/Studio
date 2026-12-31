import StudioCore
import SwiftUI

// A part or a change described in words. The server asks the language model the person chose, with their own key, and checks that
// the code compiles; this shows what came back, and puts it in the model only when they say so. StudioCore's AskPage has the words
@MainActor
final class AskTool: ObservableObject {
    // the part in place of the model
    struct Suggested: Equatable {
        let id: String
        let parts: [(part: AskPage.Preview.Part, mesh: Mesh)]
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }

    @Published private(set) var page: AskPage?  // what the server last said, nil from an older one
    @Published var words = ""
    @Published private(set) var file: Asking.File?  // suggested or being written, in the code panel
    @Published private(set) var suggested: Suggested?
    @Published private(set) var used: (id: Int, before: String?)?  // the answer once it is in the code, and the build before it
    @Published private(set) var problem: String?  // what went wrong here
    @Published private(set) var isBusy = false
    private weak var workspace: Workspace?
    private var seen: Int?  // the request whose answer was already opened
    private var wanted = false  // the part, once it's built
    private var writing: String?  // the file that was opened as it came
    private var reading: Task<Void, Never>?

    func follow(_ workspace: Workspace) { self.workspace = workspace }

    var isWorking: Bool { page?.step != nil }
    var answered: AskPage.Used? { used.map { .init(isBuilding: isBuilding($0.before), issues: issues) } }

    private func isBuilding(_ before: String?) -> Bool {
        guard let engine = workspace?.engine, let state = engine.state else { return true }
        return state.building != nil || (state.error == nil && (state.current == false || engine.report?.id == before))
    }

    private var issues: [String] {
        guard let engine = workspace?.engine else { return [] }
        return engine.state?.error.map { [$0] } ?? (engine.report.map { $0.problems + $0.notes } ?? [])
    }

    // MARK: - the request

    func ask(_ asked: String? = nil) {
        let prompt = (asked ?? words).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isBusy, let page, page.isReady, !isWorking, let workspace else { return }
        Task {
            isBusy = true
            // what is typed or slid is in the files first, so that it is sent, and nothing of it is lost
            problem = await workspace.change { await $0.send(["prompt": prompt], to: "/ask") }
            if problem == nil {
                clear()
                words = ""
            }
            isBusy = false
            read()
        }
    }

    func fix() { ask(AskPage.fixing(issues)) }

    func stop(clearing: Bool = false) {
        Task {
            _ = await workspace?.engine?.send([String: String](), to: clearing ? "/ask/clear" : "/ask/stop")
            if clearing { clear() }
            read()
        }
    }

    private func clear() {
        (used, file, problem, wanted, writing) = (nil, nil, nil, false, nil)
        suggested = nil
    }

    // another model was opened: its server has no request yet
    func reset() {
        reading?.cancel()
        (reading, page, seen) = (nil, nil, nil)
        clear()
    }

    // gives what is wrong, or nothing
    func change(_ what: AskPage.Change) async -> String? {
        isBusy = true
        defer { isBusy = false }
        if let problem = await workspace?.engine?.send(what, to: "/ask/settings") { return problem }
        _ = await load()
        return nil
    }

    func models() async -> [String] { await workspace?.engine?.askModels() ?? [] }

    // MARK: - its answer

    // again while something is on its way
    private func read() {
        reading?.cancel()
        reading = Task { [weak self] in
            while !Task.isCancelled, let wait = await self?.load() { try? await Task.sleep(nanoseconds: wait * 1_000_000) }
        }
    }

    // gives the milliseconds until the next time, nil when nothing is to come
    private func load() async -> UInt64? {
        guard let workspace, let engine = workspace.engine else { return nil }
        guard let now = await engine.askPage(), workspace.engine === engine, !Task.isCancelled else { return isWorking ? 1000 : nil }
        let before = page
        page = now
        if let answer = now.answer, seen != now.id {
            (seen, wanted) = (now.id, before != nil)  // it's shown by itself
            if before != nil, let first = answer.files.first(where: { $0.kind == "new" }) ?? answer.files.first { show(first) }
        }
        if before?.step != nil, now.step == nil {
            if now.answer?.files.isEmpty != false { file = nil }  // nothing came of what was being written
            if now.problem != nil, words.isEmpty { words = now.asked ?? "" }  // to send it again
        }
        if now.step != nil, let new = AskPage.writing(now.written ?? "").file, writing == nil || file != nil {  // else they look at another file meanwhile
            if writing == nil { workspace.showCode = true }
            writing = new.name
            file = .init(writing: new.name, new.text)
        }
        if wanted, let preview = now.preview, preview.state == .shown {
            wanted = false
            if used == nil { await look(preview, id: now.id) }
        }
        return now.preview?.state == .building ? 250 : now.step == nil ? nil : now.written?.isEmpty == false ? 250 : 700
    }

    private func look(_ preview: AskPage.Preview, id: Int) async {
        guard let base = preview.base, let url = workspace?.engine?.url else { return }
        var parts: [(AskPage.Preview.Part, Mesh)] = []
        for part in preview.parts {
            guard let mesh = await Mesh.load(url.appendingPathComponent(base + part.file), edges: part.edges.map { url.appendingPathComponent(base + $0) }, lined: true) else { return problem = "The part couldn't be loaded" }
            parts.append((part, mesh))
        }
        guard page?.id == id, used == nil, !Task.isCancelled else { return }
        workspace?.lookAtSuggested()
        suggested = Suggested(id: base, parts: parts.map { (part: $0.0, mesh: $0.1) })
    }

    func show(_ file: Asking.File) {
        (self.file, writing) = (file, file.name)
        workspace?.showCode = true
    }

    func closeFile() { if file != nil { file = nil } }

    // the part, or the model again
    func turn() {
        guard suggested == nil else { return hide() }
        wanted = true
        read()
    }

    func hide() {
        wanted = false  // also one that is still being built: they change their own model meanwhile
        if suggested != nil { suggested = nil }
    }

    func use() {
        guard let page, let answer = page.answer, !answer.edits.isEmpty, !isBusy, let workspace else { return }
        Task {
            isBusy = true
            var before: String?
            problem = await workspace.change { engine in
                if workspace.isolated != nil { workspace.isolate() }  // else only that part would be built
                before = engine.report?.id
                return await workspace.write(answer, id: page.id)
            }
            if problem == nil { (used, file) = ((page.id, before), nil) }
            isBusy = false
        }
    }

    // MARK: - what happens to the model meanwhile

    // ⌘Z took it out, or ⇧⌘Z put it back
    func moved(_ id: Int, isIn: Bool) {
        guard id == page?.id else { return }
        used = isIn ? (id, workspace?.engine?.report?.id) : nil
        suggested = nil
    }

    func modelChanged(isNew: Bool) {
        if page == nil, reading == nil { read() }
        if isNew { suggested = nil }  // the model is there, with it or without
    }

    func buildFailed() { if used != nil { hide() } }
}
