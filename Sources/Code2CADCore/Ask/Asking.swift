import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// One request to a language model: asks it, checks the code it sends, and gives it what is wrong a few times. Nothing is
// written in the project here; the answer is edits, for the person to look at and take
public struct Asking: Sendable {
    // what was said so far, so that "make it taller" goes on from an answer that wasn't taken
    public struct Talk: Sendable {
        public var files: [String: String]  // the model it is about
        public var messages: [AskProvider.Message] = []
        public var changed: [String: String] = [:]  // by the answers so far
        public var deleted: Set<String> = []
        public init(files: [String: String]) { self.files = files }

        // the same talk about the model as it is now: as it was, or with the answer in it. Nothing after any other change
        public func going(on now: [String: String]) -> Talk? {
            guard messages.count < 20 else { return nil }
            if now == files { return self }
            guard now == files.merging(changed, uniquingKeysWith: { $1 }).filter({ !deleted.contains($0.key) }) else { return nil }
            var talk = Talk(files: now)
            talk.messages = messages
            return talk
        }
    }
    public struct File: Codable, Sendable, Equatable {
        public var name, text: String  // of a deleted one, what it was
        public var kind: String  // new, changed or deleted
        public var added: [Int], removed: Int  // lines that weren't there, from 1, and how many are gone
    }
    public struct Answer: Codable, Sendable {
        public var text: String
        public var files: [File]
        public var edits: [FileEdit]
        public var problems: [String]  // still wrong after the last try
        public var tries, tokensIn, tokensOut: Int
    }

    public static let tries = 3

    public var provider: AskProvider
    public var key: String?
    public var instructions: String
    public var thinking: AskProvider.Thinking
    public var check: AskCheck
    public var parts: Bool
    public var named: String?
    public var folder: String  // the model's, from the package's
    public var scratch: URL

    public init(provider: AskProvider, key: String?, instructions: String, thinking: AskProvider.Thinking = .low, check: AskCheck, parts: Bool, named: String?, folder: String, scratch: URL) {
        (self.provider, self.key, self.instructions, self.thinking, self.check, self.parts, self.named, self.folder, self.scratch) = (provider, key, instructions, thinking, check, parts, named, folder, scratch)
    }

    // step: what it is doing, for the page, with what it wrote so far
    public func answer(_ asked: String, _ earlier: Talk, step: @escaping @Sendable (String, String) -> Void) async throws -> (Answer, Talk) {
        var talk = earlier, tokensIn = 0, tokensOut = 0
        talk.messages.append(.init(.user, talk.messages.isEmpty ? AskInstructions.request(asked, files: talk.files, named: named) : asked))
        for turn in 1... {
            let reply = try await write(talk.messages) { [name = provider.name] writes, text in
                step("\(name) is \(writes ? "writing" : "thinking")" + (turn == 1 ? "" : ", correction \(turn - 1) of \(Self.tries - 1)"), text)
            }
            (tokensIn, tokensOut) = (tokensIn + reply.tokensIn, tokensOut + reply.tokensOut)
            talk.messages.append(.init(.assistant, reply.text))
            let answer = AskAnswer(reply.text, known: Set(talk.files.keys).union(talk.changed.keys))
            talk.changed.merge(answer.files) { $1 }
            talk.deleted = talk.deleted.union(answer.deleted).subtracting(answer.files.keys)
            for name in answer.deleted { talk.changed[name] = nil }
            // a question, or only words
            if answer.isEmpty, answer.problems.isEmpty, turn == 1 { return (Answer(text: answer.text, files: [], edits: [], problems: [], tries: turn, tokensIn: tokensIn, tokensOut: tokensOut), talk) }

            step("Checking the code", "")
            let all = talk.files.merging(talk.changed) { $1 }.filter { !talk.deleted.contains($0.key) }
            var problems = answer.problems + AskAnswer.refusals(talk.changed, before: talk.files, parts: parts)
            if problems.isEmpty { problems = try check.problems(all, in: scratch) }
            try Task.checkCancellation()
            if problems.isEmpty || turn == Self.tries {
                let files = files(talk)
                return (Answer(text: answer.text, files: files, edits: problems.isEmpty ? edits(files, talk) : [], problems: problems, tries: turn, tokensIn: tokensIn, tokensOut: tokensOut), talk)
            }
            talk.messages.append(.init(.user, AskInstructions.correction(problems)))
        }
        fatalError("the last try returns")
    }

    private func files(_ talk: Talk) -> [File] {
        let changed = talk.changed.compactMap { name, text -> File? in
            guard let old = talk.files[name] else { return File(name: name, text: text, kind: "new", added: [], removed: 0) }
            if old == text { return nil }
            let difference = text.components(separatedBy: "\n").difference(from: old.components(separatedBy: "\n"))
            let added = difference.insertions.map { change in if case .insert(let at, _, _) = change { at + 1 } else { 0 } }
            return File(name: name, text: text, kind: "changed", added: added, removed: difference.removals.count)
        }
        let gone = talk.deleted.compactMap { name in talk.files[name].map { File(name: name, text: $0, kind: "deleted", added: [], removed: 0) } }
        return changed.sorted { $0.name < $1.name } + gone.sorted { $0.name < $1.name }
    }

    private func edits(_ files: [File], _ talk: Talk) -> [FileEdit] {
        files.map { file in
            let path = "\(folder)/\(file.name)", old = talk.files[file.name] ?? ""
            return switch file.kind {
            case "new": FileEdit(new: path, text: file.text)
            case "deleted": FileEdit(new: path, text: old).reversed
            default: FileEdit(file: path, text: old, changes: [.init(at: 0, old: old, new: file.text)])
            }
        }
    }

    // MARK: - the network

    // never on to another address: the key would go along
    private final class Stay: NSObject, URLSessionTaskDelegate {
        #if canImport(FoundationNetworking)
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
        #else
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
        #endif
    }

    // One answer, told as it comes: whether it writes yet, and what it wrote or thought
    func write(_ messages: [AskProvider.Message], limit: Duration? = nil, told: @escaping @Sendable (Bool, String) -> Void) async throws -> AskProvider.Reply {
        told(false, "")
        let limit = limit ?? .seconds(60 * (provider.isHere ? 30 : provider.thinks ? thinking.minutes : 15))  // a model on this Mac can be slow
        return try await withThrowingTaskGroup(of: AskProvider.Reply?.self) { group in
            group.addTask {
                do { return try await stream(messages, thinking: provider.thinks ? thinking : nil, told: told) } catch is CannotThink { return try await stream(messages, thinking: nil, told: told) }
            }
            group.addTask {
                try await Task.sleep(for: limit)
                return nil
            }
            defer { group.cancelAll() }
            if let reply = try await group.next() ?? nil { return reply }
            throw AskProblem("\(provider.name) wasn't done after \(limit.components.seconds / 60) minutes, so Studio stopped it. " +
                             (thinking == .low || !provider.thinks ? "Ask for less at a time, or choose another model" : "Let it think less, or ask for less at a time"))
        }
    }

    private struct CannotThink: Error {}

    private func stream(_ messages: [AskProvider.Message], thinking: AskProvider.Thinking?, told: @Sendable (Bool, String) -> Void) async throws -> AskProvider.Reply {
        var request = try provider.request(system: instructions, messages, key: key, thinking: thinking)
        request.timeoutInterval = 3600  // some say nothing while they think; write() has the limit
        #if canImport(FoundationNetworking)
        let session = Arriving()
        #else
        let session = URLSession(configuration: .ephemeral, delegate: Stay(), delegateQueue: nil)
        #endif
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let http = response as? HTTPURLResponse, status = http?.statusCode ?? 0
            guard status == 200, http?.mimeType == "text/event-stream" else {
                var data = Data()
                for try await byte in bytes { data.append(byte) }
                if thinking != nil, provider.refusedThinking(status, data) { throw CannotThink() }
                return try provider.reply(status, data, key: key)
            }
            var stream = AskStream(provider, key: key), last = ContinuousClock.now
            for try await line in bytes.lines {
                try stream.take(line)
                if last.duration(to: .now) > .milliseconds(200) {
                    last = .now
                    told(!stream.text.isEmpty, stream.text.isEmpty ? String(stream.thought.suffix(600)) : stream.text)
                }
            }
            try Task.checkCancellation()
            return try stream.reply()
        } catch let error as URLError { throw Self.problem(error, request) }
    }

    private static func problem(_ error: URLError, _ request: URLRequest) -> any Error {
        error.code == .cancelled ? CancellationError() : AskProblem("\(request.url?.host ?? "The provider") can't be reached: \(error.localizedDescription)")
    }

    // nothing of it is kept on disk
    public static func send(_ request: URLRequest) async throws -> (Data, Int) {
        let session = URLSession(configuration: .ephemeral, delegate: Stay(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError { throw problem(error, request) }
    }
}
