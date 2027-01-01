import AppKit
import StudioCore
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

    // for c2c, which runs swift and git: an app opened from Finder has a short PATH. The Swift that built this app comes
    // first, see `make app`, as another one would build what all projects share again
    static var environment: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["CODE2CAD_HOME"] = environment["CODE2CAD_HOME"] ?? home.path
        let folders = [Bundle.main.object(forInfoDictionaryKey: "StudioSwift") as? String, environment["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"]
        environment["PATH"] = folders.compactMap { $0 }.joined(separator: ":")
        return environment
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
    @Published private(set) var report: Report? { didSet { if report?.draft == false { builds += 1 } } }
    @Published private(set) var timing: BuildTiming?
    private(set) var builds = 0  // exact models shown so far, for their picture
    @Published private(set) var meshes: [String: Mesh] = [:]  // by part name, for the report shown
    @Published private(set) var files: [SourceFile] = []
    @Published private(set) var libraryNames = SwiftColors.Names()  // letCAD's names, for the code's colours
    @Published private(set) var symbols = Completion.Symbols()  // the LetCAD library's names, for completion
    @Published private(set) var fitMeshes: [String: Mesh] = [:]  // the overlaps between parts, by file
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
            phase = .failed("The letcad command was not found. Build it with `make install` in the letCAD Studio folder, or `swift build`.")
            return
        }
        let process = Process()
        process.executableURL = command
        process.arguments = ["view", project.path, "\(Self.freePort())", "--no-open"]
        process.environment = Paths.environment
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
        phase = .failed(errors.first ?? log.last ?? "letcad stopped")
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
                await self?.waitForNews()
            }
        }
        Task { await loadShapes() }
    }

    // until the next poll; while something is built the server answers as soon as it's done
    private func waitForNews() async {
        if let state, state.building != nil, let version = state.version,
           let changed = URL(string: "/changed?version=\(version)&seconds=0.4", relativeTo: url),
           let (_, response) = try? await URLSession.shared.data(from: changed), (response as? HTTPURLResponse)?.statusCode == 200 { return }
        try? await Task.sleep(nanoseconds: 400_000_000)
    }

    private func poll() async {
        guard let state: EngineState = await get("/state") else { return }
        self.state = state
        let timing = BuildTiming.follow(timing, building: state.building, hasError: state.error != nil, at: Date().timeIntervalSince1970)
        if timing != self.timing { self.timing = timing }
        if state.code != codeStamp {
            codeStamp = state.code
            if let files: [SourceFile] = await get("/code") { self.files = files }
        }
        guard let report = state.report, let base = state.base else { return }
        guard report.id != shownId else { return }
        shownId = report.id
        if let timed = report.timed { self.timing?.came(report.draft ? .draft : .exact, timed) }
        let files = (report.parts + report.references).map { ($0.name, $0.file, $0.edges, true) }
            + (report.clearance?.fits ?? []).compactMap { $0.file.map { ("fit:" + $0, $0, nil, false) } }
        var meshes: [String: Mesh] = [:]
        await withTaskGroup(of: (String, Mesh?).self) { group in
            for (name, file, edges, lined) in files {
                let url = self.url!.appendingPathComponent(base + file)
                let lines = edges.map { self.url!.appendingPathComponent(base + $0) }
                group.addTask { (name, await Mesh.load(url, edges: lines, lined: lined)) }
            }
            for await (name, mesh) in group { meshes[name] = mesh }
        }
        // a newer report may have come meanwhile; the latest one wins
        guard shownId == report.id else { return }
        self.fitMeshes = Dictionary(uniqueKeysWithValues: meshes.filter { $0.key.hasPrefix("fit:") }.map { (String($0.key.dropFirst(4)), $0.value) })
        self.meshes = meshes.filter { !$0.key.hasPrefix("fit:") }
        self.report = report
        if let timed = report.timed { self.timing?.shown(report.draft ? .draft : .exact, timed, at: Date().timeIntervalSince1970) }
    }

    // read with StudioCore's Completion, as the server does for the browser
    private func loadShapes() async {
        struct File: Decodable { let text: String }
        if let names: SwiftColors.Names = await get("/colors/names") { libraryNames = names }
        guard let files: [File] = await get("/shapes") else { return }
        let texts = files.map(\.text)
        symbols = await Task.detached { Completion.symbols(texts) }.value
    }

    private func get<T: Decodable>(_ path: String) async -> T? {
        guard let url = url?.appendingPathComponent(path) else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: url), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    @discardableResult
    private func post(_ path: String, _ body: some Encodable) async -> Bool {
        await send(path, body)?.status == 200
    }

    // the answer and its status, nil when the server can't be reached
    private func send(_ path: String, _ body: some Encodable) async -> (status: Int, data: Data)? {
        guard let url = url?.appendingPathComponent(path) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(body)
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    // the files as they are now, and first the state, which says the model shown is older than they are
    func reload() async {
        if let state: EngineState = await get("/state") { self.state = state }
        if let files: [SourceFile] = await get("/code") { self.files = files }
    }

    // a change to the parts: what it did, or why not. The server says it in words
    enum Answer<Done: Decodable> {
        case done(Done), problem(String)
        var problem: String? { if case .problem(let text) = self { text } else { "Something went wrong" } }
    }

    func ask<Done: Decodable>(_ path: String, _ body: some Encodable) async -> Answer<Done> {
        guard let (status, data) = await send(path, body) else { return .problem("The builder isn't running") }
        if status == 200, let done = try? JSONDecoder().decode(Done.self, from: data) { return .done(done) }
        return .problem(status == 409 ? String(decoding: data, as: UTF8.self) : "Open the model again, its builder is older than this app")
    }

    // as `ask`, where only what is wrong matters
    func send(_ body: some Encodable, to path: String) async -> String? {
        guard let (status, data) = await send(path, body) else { return "the builder isn't running" }
        return status == 200 ? nil : String(decoding: data, as: UTF8.self)
    }

    // the request described in words and its answer, see AskTool
    func askPage() async -> AskPage? { await get("/ask") }
    func askModels() async -> [String]? { await get("/ask/models") }

    // the tests of simulation.json and their answers, see TestTool
    func testPage() async -> SimulationPage? { await get("/simulation") }
    func result(_ file: String) async -> SimulationResult? {
        guard let url = url?.appendingPathComponent(file), let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return await Task.detached { try? JSONDecoder().decode(SimulationResult.self, from: data) }.value
    }

    struct TestStarted: Decodable { let result: String }  // where it will be
    func simulate(_ id: String) async -> Answer<TestStarted> { await ask("/simulate", ["id": id]) }

    // saved only if the file still says what was read. Gives what is wrong, or nothing
    func save(_ tests: SimulationFile, over old: SimulationFile) async -> String? {
        switch await send("/simulation", ["old": old, "new": tests])?.status {
        case 200: nil
        case 409: "simulation.json was changed elsewhere, so it was read again"
        default: "The change could not be saved"
        }
    }

    // what a part is made of, in its code; noPlace when that can't say it
    enum Made { case wrote(CodeEdit), noPlace, problem(String) }
    func make(_ part: String, preset: String?, custom: SimulationMaterial?) async -> Made {
        struct Asked: Encodable { let part: String; let preset: String?; let custom: SimulationMaterial? }
        guard let (status, data) = await send("/material", Asked(part: part, preset: preset, custom: custom)) else { return .problem("The builder isn't running") }
        if status == 200, let edit = try? JSONDecoder().decode(CodeEdit.self, from: data) { return .wrote(edit) }
        return status == 404 ? .noPlace : .problem(String(decoding: data, as: UTF8.self))
    }

    // slider values into the Swift files, only where they still have the old numbers
    func write(_ edits: [NumberEdit]) async -> Bool {
        let done = await post("/numbers", edits)
        if done { await reload() }
        return done
    }

    // a part as it was after one of its steps; without one its program is only compiled
    struct StepAnswer: Decodable {
        struct Part: Decodable { let name, file: String; let edges: String? }
        let base: String
        let parts: [Part]
        let problems: [String]
        let flat, needed: Bool
    }

    // what is wrong comes in its own words, as it is about the code
    func steps(_ at: StepsTool.At?, _ values: [String: Double]) async -> Answer<StepAnswer> {
        struct Asked: Encodable { let at: StepsTool.At?; let values: [String: Double] }
        guard let (status, data) = await send("/steps/at", Asked(at: at, values: values)) else { return .problem("The builder isn't running") }
        if status == 200, let done = try? JSONDecoder().decode(StepAnswer.self, from: data) { return .done(done) }
        return .problem(String(decoding: data, as: UTF8.self))
    }

    // the edges a click on the model takes, and the rule for them: the program finds them, see Server.pick
    struct PickAnswer: Decodable {
        let edges: [[[Double]]]?
        let rule: String?
        let count: Int?
        let stable: Bool?
        let picked: String?  // edge, edges or face
        let file: String?, line: Int?  // what made the face, from 1
        let error: String?
    }

    struct PickRequest: Encodable {
        struct Pick: Encodable {
            let file: String?
            let line: Int?
            let part: String
            let points: [[Double]]
            let reach: Double
            var makes: Bool?  // asks which line made the face there, instead of a rule
        }
        let values: [String: Double]
        let pick: Pick
        var at: StepsTool.At?  // the part is shown as it was after that step
    }

    enum PickResult { case answer(PickAnswer), busy, failed, offline }

    func pick(_ request: PickRequest) async -> PickResult {
        guard let (status, data) = await send("/pick", request) else { return .offline }
        if status == 409 { return .busy }
        guard status == 200, let answer = try? JSONDecoder().decode(PickAnswer.self, from: data) else { return .failed }
        return .answer(answer)
    }

    // what a size changes: the server builds a draft with it nudged, and compares them with StudioCore's SurfaceChanges
    struct Change { let name: String; let moves: Bool; let mesh: Mesh; let rates: [Double?] }  // rates: mm each triangle goes outwards for one more of the size

    enum NudgeResult { case changes([Change]), restart, failed, notNow }

    // next: the sizes asked about after it, which the server finds meanwhile
    func nudge(_ key: String, next: [String] = []) async -> NudgeResult {
        struct Answer: Decodable { struct Part: Decodable { let name: String; let moves: Bool; let file: String; let rates: [Double?]? }; let parts: [Part] }
        guard let (status, data) = await send("/nudge", [key] + next) else { return .notNow }
        if status == 404 { return .restart }
        if status == 422 { return .failed }
        guard status == 200, let answer = try? JSONDecoder().decode(Answer.self, from: data), let url else { return .notNow }
        var out: [Change] = []
        for part in answer.parts {
            if let mesh = await Mesh.load(url.appendingPathComponent(part.file)) { out.append(Change(name: part.name, moves: part.moves, mesh: mesh, rates: part.rates ?? [])) }
        }
        return .changes(out)
    }

    // builds these sizes: a draft first, then the exact model. While a slider moves, only the last value is sent
    func build(_ values: [String: Double], now: Bool) {
        pending?.cancel()
        pending = Task { [weak self] in
            if !now { try? await Task.sleep(nanoseconds: 250_000_000) }
            guard !Task.isCancelled else { return }
            self?.timing = BuildTiming(start: Date().timeIntervalSince1970)
            await self?.post("/build", values)
        }
    }

    // the exact clash check, which can take minutes: builds look for clashes on the meshes
    func check() {
        Task { await post("/check", [String: String]()) }
    }

    // the instant preview: the model's LetCAD tree for these sizes, described without OpenCascade, see Workspace.sketch
    enum SketchResult { case tree(PreviewTree), none, notNow }

    // drafts: the files typed in and not saved, shown too when only numbers changed in them
    func sketch(_ values: [String: Double], drafts: [String: String]) async -> SketchResult {
        struct Asked: Encodable { let values: [String: Double]; let drafts: [String: String] }
        guard let (status, data) = await send("/sketch", Asked(values: values, drafts: drafts)), status == 200,
              let tree = try? JSONDecoder().decode(PreviewTree.self, from: data) else { return .notNow }
        return tree.none == true ? .none : .tree(tree)
    }

    // the 2D sketches with rules, which come with it. isOlder: the code has others that aren't compiled. nil when it can't say now
    func flatSketches(_ values: [String: Double], drafts: [String: String]) async -> ([FlatSketch], isOlder: Bool)? {
        struct Asked: Encodable { let values: [String: Double]; let drafts: [String: String] }
        struct Said: Decodable { let none: Bool?; let error, code: String? }
        guard let (status, data) = await send("/sketch", Asked(values: values, drafts: drafts)), status == 200, let said = try? JSONDecoder().decode(Said.self, from: data), said.error == nil else { return nil }
        return (said.none == true ? [] : FlatSketch.all(preview: data), said.code == "older")
    }

    // while isolated, builds make only the parts shown and skip the checks; nil builds everything again
    func focus(_ parts: [String]?) {
        struct Focus: Encodable { let parts: [String]? }
        Task { await post("/focus", Focus(parts: parts)) }
    }

    // the package's tree, for the file explorer
    func folders() async -> FolderTree? { await get("/folders") }

    // a file outside the model, shown read-only
    func file(_ path: String) async -> String? {
        guard var parts = url.flatMap({ URLComponents(url: $0.appendingPathComponent("file"), resolvingAgainstBaseURL: false) }) else { return nil }
        parts.queryItems = [URLQueryItem(name: "path", value: path)]
        guard let address = parts.url, let (data, response) = try? await URLSession.shared.data(from: address),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // saves a file typed in the editor, only if it still has `old` on disk; the server compiles it and rebuilds
    func save(_ file: String, old: String, new: String) async -> Bool {
        struct Edit: Encodable { let file, old, new: String }
        let done = await post("/text", Edit(file: file, old: old, new: new))
        if done { await reload() }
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
