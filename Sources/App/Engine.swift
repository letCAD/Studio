import AppKit
import Code2CADCore
import Foundation

// Where code2CAD lives: the sources projects compile against, and the c2c command.
enum Paths {
    // CODE2CAD_HOME, else the folder this app was built from, like c2c itself
    static let home: URL = ProcessInfo.processInfo.environment["CODE2CAD_HOME"].map { URL(fileURLWithPath: $0) }
        ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // c2c next to this app's executable (`swift run` builds both into .build/debug), then the ones built in the code2CAD
    // folder (`make app` builds .build/release/c2c), then the usual install places
    static var command: URL? {
        let me = Bundle.main.executableURL?.deletingLastPathComponent()
        let places = [me?.appendingPathComponent("c2c"),
                      home.appendingPathComponent(".build/release/c2c"),
                      home.appendingPathComponent(".build/debug/c2c"),
                      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin/c2c"),
                      URL(fileURLWithPath: "/opt/homebrew/bin/c2c"),
                      URL(fileURLWithPath: "/usr/local/bin/c2c")]
        return places.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

// Runs c2c's viewer server for one model, without a browser, and talks to it with the same JSON the browser viewer uses.
// The server compiles the model, watches its code and builds drafts then the exact model, so the app and the browser
// share one engine: the browser can open the same model at `url` at the same time.
@MainActor
final class Engine: ObservableObject {
    enum Phase: Equatable {
        case starting
        case compiling
        case running
        case failed(String)
    }

    let project: URL
    @Published private(set) var phase = Phase.starting
    @Published private(set) var log: [String] = []  // what c2c printed, for when it fails
    @Published private(set) var state: EngineState?
    @Published private(set) var report: Report?
    @Published private(set) var meshes: [String: Mesh] = [:]  // by part name, for the report shown
    @Published private(set) var files: [SourceFile] = []
    @Published private(set) var shapesWords: [String] = []  // names in the Shapes library, for completion
    @Published private(set) var port: UInt16?

    private var process: Process?
    private var poller: Task<Void, Never>?
    private var shownId: String?
    private var codeStamp: Double?
    private var pending: Task<Void, Never>?  // a slider's build, sent once it stops moving for a moment

    init(project: URL) {
        self.project = project
    }

    var url: URL? { port.map { URL(string: "http://localhost:\($0)")! } }
    var name: String { report?.title.isEmpty == false ? report!.title : project.lastPathComponent }

    // MARK: - the c2c process

    func start() {
        guard process == nil else { return }
        guard let command = Paths.command else {
            phase = .failed("c2c was not found. Build it with `make install` in the code2CAD folder, or `swift build`.")
            return
        }
        let process = Process()
        process.executableURL = command
        process.arguments = ["view", project.path, "\(Self.freePort())", "--no-open"]
        var environment = ProcessInfo.processInfo.environment
        environment["CODE2CAD_HOME"] = environment["CODE2CAD_HOME"] ?? Paths.home.path
        // an app opened from Finder has a short PATH, and c2c runs swift and git
        environment["PATH"] = (environment["PATH"].map { $0 + ":" } ?? "") + "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        process.environment = environment
        process.currentDirectoryURL = project
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let lines = LineSplitter()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            let found = lines.add(data)
            Task { @MainActor in found.forEach { self?.read($0) } }
        }
        process.terminationHandler = { [weak self] ended in
            let status = ended.terminationStatus
            Task { @MainActor in self?.ended(status) }
        }
        do {
            try process.run()
            self.process = process
        } catch {
            phase = .failed("Could not start \(command.path): \(error.localizedDescription)")
        }
    }

    func stop() {
        poller?.cancel()
        pending?.cancel()
        if let process, process.isRunning { process.interrupt() }  // as Ctrl+C in the terminal
        process = nil
    }

    private func read(_ line: String) {
        log.append(line)
        if log.count > 400 { log.removeFirst(log.count - 400) }
        if line.hasPrefix("Compiling ") { phase = .compiling }
        // "Viewer: http://localhost:8790", or "Already running: …" when the browser's c2c shows this model there already
        if let found = line.firstMatch(of: #/(?:Viewer|Already running): http://localhost:(\d+)/#), let port = UInt16(found.1) {
            self.port = port
            phase = .running
            startPolling()
        }
        if line.hasPrefix("FAILED: ") { phase = .failed(String(line.dropFirst(8))) }
    }

    private func ended(_ status: Int32) {
        process = nil
        // "Already running" exits at once and leaves the other c2c serving the model, which is fine
        if case .running = phase, port != nil, status == 0 { return }
        if case .failed = phase { return }
        let errors = log.filter { $0.contains("error:") }
        phase = .failed(errors.first ?? log.last ?? "c2c stopped")
    }

    // a port nothing listens on now; c2c moves to the next free one if it is taken meanwhile, and says so
    private static func freePort() -> UInt16 {
        let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = 0
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(socket, $0, length) == 0 && getsockname(socket, $0, &length) == 0
            }
        }
        return bound ? UInt16(bigEndian: address.sin_port) : 8787
    }

    // MARK: - talking to the server

    private func startPolling() {
        poller?.cancel()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                await self?.poll()
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
        }
        Task { await loadShapes() }
    }

    private func poll() async {
        guard let state: EngineState = await get("/state") else { return }
        self.state = state
        if state.code != codeStamp {
            codeStamp = state.code
            if let files: [SourceFile] = await get("/code") { self.files = files }
        }
        guard let report = state.report, let base = state.base, report.id != shownId else { return }
        shownId = report.id
        var meshes: [String: Mesh] = [:]
        await withTaskGroup(of: (String, Mesh?).self) { group in
            for part in report.parts + report.references {
                let url = self.url!.appendingPathComponent(base + part.file)
                let name = part.name
                group.addTask { (name, await Mesh.load(url)) }
            }
            for await (name, mesh) in group { meshes[name] = mesh }
        }
        // a newer report may have come meanwhile; the latest one wins
        guard shownId == report.id else { return }
        self.meshes = meshes
        self.report = report
    }

    private func loadShapes() async {
        struct File: Decodable { let text: String }
        guard let files: [File] = await get("/shapes") else { return }
        var words = Set<String>()
        for file in files {
            for found in file.text.matches(of: #/(?:func|var|let|case|struct|enum|class)\s+([A-Za-z_]\w*)/#) { words.insert(String(found.1)) }
        }
        shapesWords = words.sorted()
    }

    private func get<T: Decodable>(_ path: String) async -> T? {
        guard let url = url?.appendingPathComponent(path) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    @discardableResult
    private func post(_ path: String, _ body: some Encodable) async -> Bool {
        guard let url = url?.appendingPathComponent(path) else { return false }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(body)
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (response as? HTTPURLResponse)?.statusCode == 200
    }

    // builds these sizes: a draft first, then the exact model. While a slider moves, only the last value is sent
    func build(_ values: [String: Double], now: Bool) {
        pending?.cancel()
        pending = Task { [weak self] in
            if !now { try? await Task.sleep(nanoseconds: 250_000_000) }
            guard !Task.isCancelled else { return }
            await self?.post("/build", values)
        }
    }

    // saves a file typed in the editor, only if it still has `old` on disk; the server compiles it and rebuilds
    func save(_ file: String, old: String, new: String) async -> Bool {
        struct Edit: Encodable { let file, old, new: String }
        let done = await post("/text", Edit(file: file, old: old, new: new))
        if done, let files: [SourceFile] = await get("/code") { self.files = files }
        return done
    }
}

// cuts a stream into lines, from the pipe's queue
private final class LineSplitter: @unchecked Sendable {
    private var rest = Data()
    private let lock = NSLock()

    func add(_ data: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        rest.append(data)
        var lines: [String] = []
        while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
            lines.append(String(decoding: rest[rest.startIndex..<end], as: UTF8.self))
            rest.removeSubrange(rest.startIndex...end)
        }
        return lines
    }
}
