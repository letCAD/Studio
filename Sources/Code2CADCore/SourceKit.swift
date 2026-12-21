import Foundation

// Xcode's completion, from SourceKit-LSP: the language server Apple ships with Swift, which knows the model's
// package, its dependencies and their types. The Mac app's editor asks it as you type; the browser's word list
// (Completion) is the fallback when it isn't there or has no answer yet.
//
// JSON-RPC over the server's stdin and stdout, each message after a Content-Length header. Positions are UTF-16,
// as NSTextView counts them.
public actor SourceKit {
    public struct Item: Sendable, Equatable {
        public let label: String  // "Cylinder(d: Double, h: Double)"
        public let insert: String  // with `${1:placeholder}`s, as LSP snippets
        public let detail: String?  // the type, or what it returns
        public let kind: Int?  // LSP's CompletionItemKind
        public let from: Int?  // where the replaced word starts, UTF-16, when the server says
        public let filter: String  // what is matched against the typed word
        public let documentation: String?
    }

    private let executable: URL
    private let arguments: [String]
    private let root: URL
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var nextId = 1
    private var waiting: [Int: CheckedContinuation<Data?, Never>] = [:]  // the result as JSON, in an array
    private var versions: [URL: Int] = [:]
    private var ready = false
    private var starting: Task<Bool, Never>?
    public private(set) var failed = false  // it couldn't be started: the word list answers instead

    // `xcrun sourcekit-lsp` on a Mac with Xcode or the command line tools; the toolchain's own elsewhere
    public init(executable: URL, arguments: [String] = [], root: URL) {
        self.executable = executable
        self.arguments = arguments
        self.root = root
    }

    // starts the server and introduces the package, once however many ask; false when it can't be started
    public func start() async -> Bool {
        if ready { return true }
        if let starting { return await starting.value }
        let task = Task { await self.launch() }
        starting = task
        let started = await task.value
        failed = !started
        return started
    }

    private func launch() async -> Bool {
        let process = Process()
        let stdin = Pipe(), stdout = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = root
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            Task { await self.received(data) }
        }
        process.terminationHandler = { [weak self] _ in
            guard let self else { return }
            Task { await self.stopped() }
        }
        do { try process.run() } catch { return false }
        self.process = process
        input = stdin.fileHandleForWriting
        let capabilities: [String: Any] = [
            "textDocument": [
                "completion": ["completionItem": ["snippetSupport": true, "documentationFormat": ["plaintext"]]],
                "synchronization": ["didSave": true],
            ],
            "general": ["positionEncodings": ["utf-16"]],
        ]
        let answer = await request("initialize", [
            "processId": Int(ProcessInfo.processInfo.processIdentifier), "rootUri": root.absoluteString,
            "capabilities": capabilities, "initializationOptions": ["backgroundIndexing": true],
        ])
        guard answer != nil else { stop(); return false }
        notify("initialized", [:])
        ready = true
        return true
    }

    public func stop() {
        starting = nil
        input = nil
        process?.terminate()
        stopped()
    }

    private func stopped() {
        ready = false
        process = nil
        for (_, wait) in waiting { wait.resume(returning: nil) }
        waiting = [:]
    }

    public var running: Bool { ready }

    // the file's whole text, as it is in the editor
    public func show(_ file: URL, _ text: String) {
        guard ready else { return }
        if let version = versions[file] {
            versions[file] = version + 1
            notify("textDocument/didChange", ["textDocument": ["uri": file.absoluteString, "version": version + 1], "contentChanges": [["text": text]]])
        } else {
            versions[file] = 1
            notify("textDocument/didOpen", ["textDocument": ["uri": file.absoluteString, "languageId": "swift", "version": 1, "text": text]])
        }
    }

    // what fits at the caret, the server's order; nil when there is no answer
    public func complete(_ file: URL, _ text: String, caret: Int) async -> [Item]? {
        guard ready else { return nil }
        show(file, text)
        let (line, character) = Self.position(text, caret)
        guard let answer = await request("textDocument/completion", [
            "textDocument": ["uri": file.absoluteString], "position": ["line": line, "character": character],
        ]) else { return nil }
        let items = (answer as? [String: Any])?["items"] as? [[String: Any]] ?? answer as? [[String: Any]] ?? []
        let lines = text.utf16.split(separator: 10, omittingEmptySubsequences: false).map(\.count)
        func offset(_ position: [String: Any]?) -> Int? {
            guard let line = position?["line"] as? Int, let character = position?["character"] as? Int, line < lines.count else { return nil }
            return lines[..<line].reduce(0) { $0 + $1 + 1 } + character
        }
        return items.map { item in
            let label = item["label"] as? String ?? ""
            let edit = item["textEdit"] as? [String: Any]
            let insert = edit?["newText"] as? String ?? item["insertText"] as? String ?? label
            let from = offset((edit?["range"] as? [String: Any])?["start"] as? [String: Any])
            let documentation = item["documentation"] as? String ?? (item["documentation"] as? [String: Any])?["value"] as? String
            return Item(label: label, insert: insert, detail: item["detail"] as? String, kind: item["kind"] as? Int, from: from,
                        filter: item["filterText"] as? String ?? label, documentation: documentation)
        }
    }

    // MARK: - JSON-RPC

    static func position(_ text: String, _ caret: Int) -> (line: Int, character: Int) {
        var line = 0, start = 0
        for (i, unit) in text.utf16.prefix(caret).enumerated() where unit == 10 { line += 1; start = i + 1 }
        return (line, caret - start)
    }

    private func request(_ method: String, _ params: [String: Any]) async -> Any? {
        let id = nextId
        nextId += 1
        guard send(["jsonrpc": "2.0", "id": id, "method": method, "params": params]) else { return nil }
        let data = await withCheckedContinuation { waiting[id] = $0 }
        return data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [Any] }?.first
    }

    private func notify(_ method: String, _ params: [String: Any]) {
        _ = send(["jsonrpc": "2.0", "method": method, "params": params])
    }

    private func send(_ message: [String: Any]) -> Bool {
        guard let input, let body = try? JSONSerialization.data(withJSONObject: message) else { return false }
        var data = Data("Content-Length: \(body.count)\r\n\r\n".utf8)
        data.append(body)
        do { try input.write(contentsOf: data) } catch { return false }
        return true
    }

    private func received(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
            let header = String(decoding: buffer[buffer.startIndex..<headerEnd.lowerBound], as: UTF8.self)
            guard let lengthLine = header.split(separator: "\r\n").first(where: { $0.lowercased().hasPrefix("content-length:") }),
                  let length = Int(lengthLine.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) else {
                buffer = Data(buffer[headerEnd.upperBound...])
                continue
            }
            guard buffer.distance(from: headerEnd.upperBound, to: buffer.endIndex) >= length else { return }
            let bodyEnd = buffer.index(headerEnd.upperBound, offsetBy: length)
            let body = Data(buffer[headerEnd.upperBound..<bodyEnd])
            buffer = Data(buffer[bodyEnd...])
            guard let message = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { continue }
            if let id = message["id"] as? Int, message["method"] == nil {
                let result = message["result"].map { $0 is NSNull ? [:] as [String: Any] : $0 }
                waiting.removeValue(forKey: id)?.resume(returning: result.flatMap { try? JSONSerialization.data(withJSONObject: [$0]) })
            } else if let id = message["id"], let method = message["method"] as? String {
                // the server asking something, such as registering capabilities or creating a progress token: say yes
                _ = method
                _ = send(["jsonrpc": "2.0", "id": id, "result": NSNull()])
            }
        }
    }
}
