import Foundation

// What the Ask panel shows, as the server tells the browser page and the Mac app
public struct AskPage: Codable, Sendable {
    public struct Provider: Codable, Sendable { public let id, name, address, model: String; public let keys: String? }

    // the answer as a part, see the server's AskPreview
    public struct Preview: Codable, Sendable {
        public struct Part: Codable, Sendable {
            public let name, file: String, edges: String?, color: Int, ghost: Bool
            public init(name: String, file: String, edges: String?, color: Int, ghost: Bool) { (self.name, self.file, self.edges, self.color, self.ghost) = (name, file, edges, color, ghost) }
        }
        public enum State: String, Codable, Sendable { case building, shown, failed }
        public let state: State
        public let base: String?  // where the parts' files are
        public let parts: [Part]
        public let problems: [String]  // what the build found, or why there is none
        public init(_ state: State, base: String? = nil, parts: [Part] = [], problems: [String] = []) { (self.state, self.base, self.parts, self.problems) = (state, base, parts, problems) }
    }

    public struct Change: Codable, Sendable {
        public var provider: String
        public var model, address: String?
        public var key: String?  // a new one, "" to forget it, nil to leave it
        public var thinking: AskProvider.Thinking?
        public init(provider: String, model: String? = nil, address: String? = nil, key: String? = nil, thinking: AskProvider.Thinking? = nil) {
            (self.provider, self.model, self.address, self.key, self.thinking) = (provider, model, address, key, thinking)
        }
    }

    public let providers: [Provider]  // with the address and the model chosen for each
    public let provider: String
    public let host: String  // where the request and the code go
    public let hasKey, needsKey: Bool
    public let keptIn: String  // where the key is
    public let thinking: AskProvider.Thinking?  // nil if this one can't be told
    public var step: String?  // while it is working
    public var written: String?  // so far
    public var seconds: Int?
    public var id = 0  // of the request, to tell a new answer
    public var asked: String?
    public var answer: Asking.Answer?
    public var problem: String?
    public var preview: Preview?

    public init(_ settings: AskSettings, hasKey: Bool) {
        let chosen = settings.chosen
        providers = AskProvider.all.map { one in
            var own = settings
            own.provider = one.id
            return Provider(id: one.id, name: one.name, address: own.chosen.address, model: own.chosen.model, keys: one.keys)
        }
        (provider, host, self.hasKey, needsKey, keptIn) = (chosen.id, chosen.host, hasKey, !chosen.isHere, AskKey.place)
        thinking = chosen.thinks ? settings.thinking ?? .low : nil
    }

    // MARK: - in words, as the browser page's ask.js says it

    public var isReady: Bool { !needsKey || hasKey }

    public var chosen: String {
        guard isReady, let one = providers.first(where: { $0.id == provider }) else { return "Choose a provider and add your key" }
        return "\(one.name), \(one.model.isEmpty ? "no model chosen" : one.model)"
    }

    public var goes: String { "Sends your words, this model’s Swift files and letCAD’s reference to \(host)\(needsKey ? ", which charges it to your key" : ""). You see the part before it’s in your code." }

    // the answer once it is in the code. issues: what its build found
    public struct Used { public var isBuilding: Bool, issues: [String]; public init(isBuilding: Bool, issues: [String]) { (self.isBuilding, self.issues) = (isBuilding, issues) } }

    public func says(_ used: Used?) -> String {
        guard problem == nil else { return problem! }
        guard let answer else { return "" }
        let now = if !answer.problems.isEmpty { "It still doesn’t work after \(answer.tries) tries, so it can’t be used. Say it in another way, or ask for less at a time." }
            else if let used { used.isBuilding ? "In the model, building it…" : used.issues.isEmpty ? "In the model, built and checked. ⌘Z takes it out again." : "In the model, but the build says:" }
            else if answer.files.isEmpty { "" }
            else {
                switch preview?.state {
                case nil: "It compiles. Look at the code, then use it."
                case .building: "It compiles. Building the part…"
                case .failed: "The part can’t be shown: \(preview?.problems.first ?? "the build failed")"
                case .shown: preview?.problems.isEmpty == true ? "It builds without problems. Use it, or ask for a change." : "It builds, but:"
                }
            }
        return [answer.text, now].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    // listed under that
    public func wrong(_ used: Used?) -> [String] {
        if let problems = answer?.problems, !problems.isEmpty { return problems }
        if let used { return used.isBuilding ? [] : used.issues }
        return preview?.state == .shown ? preview?.problems ?? [] : []
    }

    public var count: String {
        guard step == nil, let answer, answer.tokensIn > 0 else { return "" }
        let number = { (n: Int) in n.formatted(.number.locale(Locale(identifier: "en_US"))) }
        return "\(number(answer.tokensIn)) tokens sent, \(number(answer.tokensOut)) received\(answer.tries > 1 ? ", in \(answer.tries) tries" : "")"
    }

    public static func fixing(_ issues: [String]) -> String { "The build says:\n\(issues.map { "- \($0)" }.joined(separator: "\n"))\n\nPut it right." }

    // what is written so far: the file under way, once it has its name, and the words around the code
    public static func writing(_ text: String) -> (words: String, file: (name: String, text: String)?) {
        let lines = text.components(separatedBy: "\n")
        var words: [String] = [], file: (name: String, lines: [String])?, isCode = false
        for (n, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                isCode.toggle()
                if isCode { file = n == lines.count - 1 ? nil : trimmed.wholeMatch(of: /```\w*[ \t]+(?:[\w+-]+\/)*([\w+-]+\.swift)/).map { (String($0.1), []) } }
            } else if isCode { file?.lines.append(line) } else { words.append(line) }
        }
        return (words.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), file.map { ($0.name, $0.lines.joined(separator: "\n")) })
    }
}

extension Asking.File {
    // on its way
    public init(writing name: String, _ text: String) { self.init(name: name, text: text, kind: "writing", added: [], removed: 0) }

    // its new lines, to mark
    public var hunks: [GitHunk] {
        added.sorted().reduce(into: []) { hunks, line in
            if let last = hunks.last, last.at + last.count == line - 1 { hunks[hunks.count - 1] = GitHunk(at: last.at, count: last.count + 1) } else { hunks.append(GitHunk(at: line - 1, count: 1)) }
        }
    }
}
