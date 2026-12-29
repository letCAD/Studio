import Code2CADCore
import Foundation
import enum LetCAD.Picking

// The viewer's Ask panel: the request under way, its answer until it is taken or cleared, and which model is asked. All of
// it is used on the server's queue. The key is only read when it is needed, and never sent to the page
final class Asker: @unchecked Sendable {
    struct Page: Encodable {
        struct Provider: Encodable { let id, name, address, model: String; let keys: String? }
        let providers: [Provider]  // with the address and the model chosen for each
        let provider: String
        let host: String  // where the request and the code go
        let hasKey, needsKey: Bool
        let keptIn: String  // where the key is
        let thinking: String?  // low, medium or high, nil if this one can't be told
        let step: String?  // while it is working
        let written: String?  // so far
        let seconds: Int?
        let id: Int  // of the request, for the page to tell a new answer
        let asked: String?
        let answer: Asking.Answer?
        let problem: String?
        let preview: AskPreview.Page?  // the answer as a part
    }
    struct Change: Decodable {
        let provider: String
        let model, address: String?
        let key: String?  // a new one, "" to forget it, nil to leave it
        let thinking: AskProvider.Thinking?
    }

    private let queue: DispatchQueue
    private var settings = AskSettings.load()
    private var hasKey: [String: Bool] = [:]  // by address
    private var talk: Asking.Talk?
    private var work: (task: Task<Void, Never>, step: String, written: String, since: Date)?
    private var id = 0
    private var asked: String?, answer: Asking.Answer?, problem: String?

    private let preview: AskPreview

    init(_ queue: DispatchQueue, preview: AskPreview) { (self.queue, self.preview) = (queue, preview) }

    var isWorking: Bool { work != nil }

    // `security` can wait for the person to unlock the Keychain, so it never runs on the server's queue
    private func away<T: Sendable>(_ work: @escaping @Sendable () -> T, then: @escaping @Sendable (T) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [queue] in
            let found = work()
            queue.async { then(found) }
        }
    }

    func page(_ done: @escaping @Sendable (Page) -> Void) {
        let address = settings.chosen.address
        if hasKey[address] != nil { return done(page()) }
        away({ AskKey.exists(for: address) }) { [self] in
            hasKey[address] = $0
            done(page())
        }
    }

    private func page() -> Page {
        let chosen = settings.chosen
        let providers = AskProvider.all.map { one in
            var own = settings
            own.provider = one.id
            return Page.Provider(id: one.id, name: one.name, address: own.chosen.address, model: own.chosen.model, keys: one.keys)
        }
        return Page(providers: providers, provider: chosen.id, host: chosen.host, hasKey: hasKey[chosen.address] ?? false, needsKey: !chosen.isHere, keptIn: AskKey.place, thinking: chosen.thinks ? (settings.thinking ?? .low).rawValue : nil, step: work?.step, written: work?.written,
                    seconds: work.map { Int(Date().timeIntervalSince($0.since)) }, id: id, asked: asked, answer: answer, problem: problem, preview: preview.page)
    }

    // done: what is wrong, or nothing
    func change(_ asked: Change, _ done: @escaping @Sendable (String?) -> Void) {
        guard !isWorking else { return done("It is still writing") }
        guard AskProvider.all.contains(where: { $0.id == asked.provider }) else { return done("Studio doesn't know this provider") }
        var new = AskSettings.load()  // another window may have changed it
        new.provider = asked.provider
        if let model = asked.model?.trimmingCharacters(in: .whitespacesAndNewlines) { new.models[asked.provider] = model }
        if let thinking = asked.thinking { new.thinking = thinking }
        if asked.provider == AskProvider.own, let typed = asked.address {
            guard let address = AskProvider.address(typed) else { return done("The address has to start with https://, or be on this computer, like http://localhost:11434/v1") }
            new.address = address
        }
        let address = new.chosen.address, key = asked.key?.trimmingCharacters(in: .whitespacesAndNewlines), settings = new
        away({ () -> String? in
            do {
                if let key { if key.isEmpty { AskKey.remove(for: address) } else { try AskKey.save(key, for: address) } }
                try settings.save()
                return nil
            } catch { return "\(error)" }
        }) { [self] problem in
            hasKey[address] = nil
            if problem == nil { self.settings = settings }
            done(problem)
        }
    }

    // what the key can use, asked from the provider; done: the names, or what is wrong
    func models(_ done: @escaping @Sendable ([String], String?) -> Void) {
        let provider = settings.chosen
        Task.detached { [queue] in
            do {
                let key = AskKey.read(for: provider.address)
                let (data, status) = try await Asking.send(provider.modelsRequest(key: key))
                let names = try provider.models(status, data, key: key)
                queue.async { done(names, nil) }
            } catch { queue.async { done([], "\(error)") } }
        }
    }

    func start(_ prompt: String, _ files: [String: String], project: Project, code2cad: URL, folder: String, scratch: URL) {
        let earlier = talk?.going(on: files) ?? Asking.Talk(files: files)  // afresh once the code was changed otherwise
        let provider = settings.chosen, thinking = settings.thinking ?? .low
        id = max(id + 1, Int(Date().timeIntervalSince1970 * 1000))  // the page remembers which answer was taken, also after a restart
        let turn = id
        (asked, answer, problem) = (prompt, nil, nil)
        preview.clear()
        let task = Task.detached { [self] in
            @Sendable func say(_ step: String, _ written: String) { queue.async { [self] in if id == turn { work?.step = step; work?.written = written } } }
            do {
                let key = AskKey.read(for: provider.address)
                guard key != nil || provider.isHere else { throw AskProblem("There is no key for \(provider.name) yet") }
                guard !provider.model.isEmpty else { throw AskProblem("Choose a model first") }
                let parts = (try? PackageInfo.load(project.root))?.targets.first { $0.name == project.module }?.products.contains("Parts") ?? false
                let asking = Asking(provider: provider, key: key,
                                    instructions: AskInstructions.text(sources: letCADSources(code2cad), examples: code2cad.appendingPathComponent("Examples"), parts: parts),
                                    thinking: thinking, check: AskCheck(project, code2cad: code2cad), parts: parts, named: (try? Config.load(project.folder))?.model, folder: folder,
                                    scratch: scratch.appendingPathComponent("ask-\(turn)"))
                let (answer, talk) = try await asking.answer(prompt, earlier, step: say)
                finish(turn, answer, talk, nil, of: project)
            } catch is CancellationError {} catch {
                finish(turn, nil, nil, "\(error)")
            }
        }
        work = (task, "Starting", "", Date())
    }

    private func finish(_ turn: Int, _ answer: Asking.Answer?, _ talk: Asking.Talk?, _ problem: String?, of project: Project? = nil) {
        queue.async { [self] in
            guard id == turn, work != nil else { return }  // stopped, or cleared
            work = nil
            (self.answer, self.problem) = (answer, problem)
            if let talk { self.talk = talk }  // after an error the request can be sent again as it was
            if let project, let answer, !answer.edits.isEmpty { preview.show(project, answer.edits) }
        }
    }

    // the server ends
    func stopLooking() { preview.clear() }

    func stop() {
        work?.task.cancel()
        work = nil
    }

    func clear() {
        stop()
        preview.clear()
        (talk, asked, answer, problem) = (nil, nil, nil, nil)
    }
}
