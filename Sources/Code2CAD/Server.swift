import Code2CADCore
import Foundation
import Network

// serves the viewer on this Mac only, compiles saved code and rebuilds the model in child processes
final class Server<D: Design>: @unchecked Sendable {
    private struct State: Encodable {
        let building: String?
        let error: String?
        let base: String?
        let report: Report?
        let code: Double  // changes when a source file does
    }
    private struct NumberEdit: Decodable {
        let file: String
        let line, column: Int  // from 0
        let old, new: String
    }
    // a draft with one size changed a little, to show on the page which surfaces it moves
    private struct Nudge {
        let connection: NWConnection
        let key: String
        let folder: URL
        var values: [[String: Double]]  // left to try
        var process: Process?
        var ready = false
    }
    private struct Source: Encodable {
        let name, text: String
    }

    private let root: URL
    private let port: UInt16
    private let queue = DispatchQueue(label: "code2cad.server")  // all state is used here only
    private let previews: URL
    private let sources: URL
    private let viewer = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("viewer")
    private var code: [String: Date] = [:]
    private var timer: DispatchSourceTimer?
    private var compiler: Process?
    private var waiting = false  // the next build needs the code that is being compiled
    private var compiled = SizeCode([:])  // what the program was made from
    private var latest = SizeCode([:])
    private var codeError: String?
    private var values: [String: Double] = [:]  // sizes of the latest build
    private var shown: (base: String, folder: URL, date: Date)?
    private var child: Process?
    private var stage: String?
    private var failure: String?
    private var generation = 0
    private var nudge: Nudge?
    private var nudges = 0
    private var plain: (folder: URL, process: Process?)?  // a draft without the nudge, kept until the model changes

    private let project: Project
    private let code2cad: URL  // the package, to compile the runner

    private let open: Bool  // the browser, once listening
    private var listener: NWListener?
    private var opening: URL?  // the model to switch to, once the port is free
    // the folder tree starts here: where c2c was opened, if this model is under it, else the package
    private var top: URL {
        let given = ProcessInfo.processInfo.environment["CODE2CAD_TOP"].map { URL(fileURLWithPath: $0).standardizedFileURL }
        return given.flatMap { project.folder.standardizedFileURL.path.hasPrefix($0.path + "/") ? $0 : nil } ?? root
    }

    init(project: Project, code2cad: URL, open: Bool, port: UInt16) {
        self.open = open
        self.project = project
        self.code2cad = code2cad
        root = project.root
        self.port = port
        previews = root.appendingPathComponent(".build/preview-\(project.module)-\(port)")  // one per viewer, as several can be open
        sources = project.sources
    }

    func run() throws -> Never {
        let options = NWParameters.tcp
        options.allowLocalEndpointReuse = true
        options.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let listener = try NWListener(using: options)
        listener.newConnectionHandler = { [self] connection in
            connection.start(queue: queue)
            receive(connection, Data())
        }
        listener.stateUpdateHandler = { [self] state in
            switch state {
            case .ready:
                print("Viewer: http://localhost:\(port)  (Ctrl+C to stop)")
                fflush(stdout)
                openBrowser()
                try? FileManager.default.removeItem(at: previews)
                code = codeDates()
                latest = SizeCode(texts())
                compiled = latest
                keepProgram()
                refresh()
                if shown == nil || code.values.contains(where: { $0 > shown!.date }) { rebuild(values) }
                watchCode()
            case .failed(.posix(.EADDRINUSE)), .waiting(.posix(.EADDRINUSE)):
                print("Already running: http://localhost:\(port)")
                openBrowser()
                exit(0)
            case .failed(let error): print("FAILED: port \(port), \(error)"); exit(1)
            case .cancelled: if let opening { switchTo(opening) }
            default: break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
        dispatchMain()
    }

    private func openBrowser() {
        guard open else { return }
        let browser = Process()
        browser.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        browser.arguments = ["http://localhost:\(port)"]
        try? browser.run()
        browser.waitUntilExit()
    }

    // MARK: - builds

    // picks up a finished `make build`
    private func refresh() {
        let folder = project.folder.appendingPathComponent("out")
        let file = folder.appendingPathComponent("report.json")
        guard let date = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date else { return }
        if shown == nil || date > shown!.date {
            shown = ("/out/", folder, date)
            failure = nil
            values = [:]
            dropNudges()
        }
    }

    private func rebuild(_ values: [String: Double]) {
        self.values = values
        generation += 1
        dropNudges()
        child?.terminate()
        child = nil
        failure = nil
        if !waiting { start(values, draft: true, generation) }  // else it starts once the code is compiled
    }

    // MARK: - code

    private func codeDates() -> [String: Date] {
        let files = (try? FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)) ?? []
        var dates: [String: Date] = [:]
        for file in files where file.pathExtension == "swift" {
            dates[file.lastPathComponent] = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        }
        let config = Config.file(in: project.folder)  // also recompiled, it can change the sizes
        dates[config.lastPathComponent] = try? FileManager.default.attributesOfItem(atPath: config.path)[.modificationDate] as? Date
        return dates
    }

    private func texts() -> [String: String] {
        var texts: [String: String] = [:]
        for name in code.keys where name.hasSuffix(".swift") { texts[name] = try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8) }
        texts["code2cad.json"] = try? String(contentsOf: Config.file(in: project.folder), encoding: .utf8)
        return texts
    }

    private func watchCode() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 0.25)
        timer.setEventHandler { [self] in
            let now = codeDates()
            guard now != code else { return }
            code = now
            codeChanged()
        }
        timer.resume()
        self.timer = timer
    }

    private func codeChanged() {
        let before = latest
        latest = SizeCode(texts())
        guard latest != before else { return }
        for key in latest.changes(from: before).keys { values[key] = nil }  // the code was changed last, so it wins over the slider
        generation += 1
        dropNudges()
        child?.terminate()
        child = nil
        stage = nil
        codeError = nil
        // new sizes are given to the program we have, and compiled meanwhile
        waiting = !latest.differsOnlyInSizes(from: compiled)
        compile()
        if !waiting { rebuild(values) }
    }

    // the page can only swap numbers for numbers, and only if the files still have the old ones there. All of them or none
    private func change(_ edits: [NumberEdit]) -> Bool {
        var before: [String: String] = [:]
        var after: [String: [String]] = [:]
        for edit in edits {
            guard code[edit.file] != nil, edit.old.wholeMatch(of: /\d+(\.\d+)?/) != nil, edit.new.wholeMatch(of: /\d{1,6}(\.\d{1,6})?/) != nil else { return false }
            if after[edit.file] == nil {
                guard let text = try? String(contentsOf: sources.appendingPathComponent(edit.file), encoding: .utf8) else { return false }
                before[edit.file] = text
                after[edit.file] = text.components(separatedBy: "\n")
            }
            guard let lines = after[edit.file], lines.indices.contains(edit.line) else { return false }
            let line = lines[edit.line] as NSString
            let range = NSRange(location: edit.column, length: edit.old.utf16.count)
            guard edit.column >= 0, edit.column <= line.length - range.length, line.substring(with: range) == edit.old else { return false }
            after[edit.file]![edit.line] = line.replacingCharacters(in: range, with: edit.new)
        }
        var done = true
        for (name, lines) in after where done { done = write(lines.joined(separator: "\n"), to: name) }
        if !done { for (name, text) in before { _ = write(text, to: name) } }
        code = codeDates()
        codeChanged()
        return done
    }

    private func write(_ text: String, to name: String) -> Bool {
        (try? text.write(to: sources.appendingPathComponent(name), atomically: true, encoding: .utf8)) != nil
    }

    // this server keeps running, the next build uses the new program
    private func compile() {
        compiler?.terminate()
        let process = Process()
        let output = root.appendingPathComponent(".build/compile-\(project.module)-\(generation).txt")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        let log = try? FileHandle(forWritingTo: output)
        let source = latest
        do {
            let problems = try writeHarness(project, code2cad: code2cad)
            if let first = problems.first { throw ConfigError(first) }
        } catch {
            codeError = "\(error)"
            waiting = false
            return
        }
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.currentDirectoryURL = project.harness
        process.arguments = ["swift", "build", "--product", project.runnerName]
        process.standardOutput = log
        process.standardError = log
        process.terminationHandler = { [self] process in
            queue.async { self.finishedCompiling(process, source, output) }
        }
        do {
            try process.run()
            compiler = process
            if waiting { stage = "code" }
        } catch {
            compiler = nil
            codeError = "\(error)"
        }
    }

    private func finishedCompiling(_ process: Process, _ source: SizeCode, _ output: URL) {
        let text = (try? String(contentsOf: output, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: output)
        guard process === compiler else { return }
        compiler = nil
        if waiting { stage = nil }
        guard process.terminationStatus == 0 else {
            codeError = firstError(text)
            waiting = false  // sizes can still be changed, with the last good program
            return
        }
        compiled = source
        keepProgram()
        guard waiting else { return }
        waiting = false
        rebuild(values)
    }

    // builds use a copy, the compiler may be replacing the original
    private var program: URL { Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent(Bundle.main.executableURL!.lastPathComponent + "-builder-\(port)") }
    private func keepProgram() {
        try? FileManager.default.removeItem(at: program)
        try? FileManager.default.copyItem(at: Bundle.main.executableURL!, to: program)
    }

    // "error: /path/Cap.swift:8:24 message" or "/path/Cap.swift:8:24: error: message" becomes "Cap.swift, line 8: message"
    private func firstError(_ text: String) -> String {
        let text = text.replacing(/\u{1B}\[[0-9;]*m/, with: "").replacing(/\u{1B}\]8;;[^\u{1B}]*\u{1B}\\/, with: "")  // colours and links
        let errors = text.split(separator: "\n").filter { $0.contains("error: ") }
        for line in errors {
            guard let found = line.firstMatch(of: /(\w+\.swift):(\d+):\d+:? (?:error: )?(.+)/) else { continue }
            return "\(found.1), line \(found.2): \(String(found.3).components(separatedBy: ": FixIt(")[0])"
        }
        return errors.first.map { String($0.prefix(300)) } ?? "The code could not be compiled"
    }

    private func arguments(_ values: [String: Double], _ folder: URL, draft: Bool) throws -> [String] {
        let params = folder.appendingPathComponent("params.json")
        try JSONEncoder().encode(values).write(to: params)
        let defaults = folder.appendingPathComponent("defaults.json")
        try JSONEncoder().encode(latest.changes(from: compiled)).write(to: defaults)
        return ["build", folder.path, "--params", params.path, "--defaults", defaults.path] + (draft ? ["--draft"] : [])
    }

    private func start(_ values: [String: Double], draft: Bool, _ turn: Int) {
        let name = "\(turn)-\(draft ? "draft" : "exact")"
        let folder = previews.appendingPathComponent(name)
        let process = Process()
        let output = folder.appendingPathComponent("log.txt")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: output.path, contents: nil)
            let log = try FileHandle(forWritingTo: output)
            process.executableURL = program
            process.currentDirectoryURL = project.folder
            process.arguments = try arguments(values, folder, draft: draft)
            process.standardOutput = log
            process.standardError = log
            process.terminationHandler = { [self] _ in
                queue.async { self.finished(values, draft, turn, name, folder, output) }
            }
            try process.run()
            child = process
            stage = draft ? "draft" : "exact"
        } catch {
            stage = nil
            failure = "\(error)"
        }
    }

    private func finished(_ values: [String: Double], _ draft: Bool, _ turn: Int, _ name: String, _ folder: URL, _ log: URL) {
        guard turn == generation else {
            try? FileManager.default.removeItem(at: folder)
            return
        }
        child = nil
        stage = nil
        guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("report.json").path) else {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            failure = text.split(separator: "\n").last { $0.hasPrefix("FAILED: ") }.map { String($0.dropFirst(8)) } ?? "The build crashed"
            return
        }
        let old = shown?.folder
        shown = ("/preview/\(name)/", folder, Date())
        if let old, old.path.hasPrefix(previews.path) { removeLater(old) }
        if draft { start(values, draft: false, turn) }
    }

    // MARK: - what a size changes

    private func startNudge(_ key: String, _ connection: NWConnection) {
        stopNudge()
        guard stage != "draft", stage != "code", let shown,
              let report = try? JSONDecoder().decode(Report.self, from: Data(contentsOf: shown.folder.appendingPathComponent("report.json"))),
              let size = report.values.first(where: { $0.key == key }) else { return send(connection, 409, "text/plain", Data("not now".utf8)) }
        let step = min(1, max(0.4, 0.04 * (size.max - size.min)))
        let tries = [step, -step, step / 2, -step / 2].map { size.value + $0 }.filter((size.min...size.max).contains)
        nudges += 1
        nudge = Nudge(connection: connection, key: key, folder: previews.appendingPathComponent("nudge-\(nudges)"),
                      values: tries.map { values.merging([key: $0]) { $1 } })
        if plain == nil {
            let folder = previews.appendingPathComponent("plain-\(nudges)")
            plain = (folder, nil)
            plain?.process = sample(values, folder) { [self] done in
                guard plain?.folder == folder else { return }
                plain?.process = nil
                if done { answerNudge() } else { failNudge(); plain = nil }
            }
        }
        tryNudge()
    }

    private func tryNudge() {
        guard let folder = nudge?.folder else { return }
        guard nudge?.values.isEmpty == false, let values = nudge?.values.removeFirst() else { return failNudge() }
        nudge?.process = sample(values, folder) { [self] done in
            guard nudge?.folder == folder else { return }
            nudge?.process = nil
            nudge?.ready = done
            done ? answerNudge() : tryNudge()
        }
    }

    private func sample(_ values: [String: Double], _ folder: URL, _ done: @escaping @Sendable (Bool) -> Void) -> Process? {
        let process = Process()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            process.executableURL = program
            process.currentDirectoryURL = project.folder
            process.arguments = try arguments(values, folder, draft: true)
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { [self] _ in
                queue.async { done(FileManager.default.fileExists(atPath: folder.appendingPathComponent("report.json").path)) }
            }
            try process.run()
            return process
        } catch {
            queue.async { done(false) }
            return nil
        }
    }

    private func answerNudge() {
        guard let nudge, nudge.ready, let plain, plain.process == nil else { return }
        self.nudge = nil
        let folders = ["before": "/preview/\(plain.folder.lastPathComponent)/", "after": "/preview/\(nudge.folder.lastPathComponent)/"]
        send(nudge.connection, 200, "application/json", (try? JSONEncoder().encode(folders)) ?? Data())
        removeLater(nudge.folder)
    }

    private func failNudge() {
        guard let nudge else { return }
        stopNudge(422)
        removeLater(nudge.folder)
    }

    private func stopNudge(_ status: Int = 409) {
        guard let old = nudge else { return }
        nudge = nil
        old.process?.terminate()
        send(old.connection, status, "text/plain", Data("stopped".utf8))
        removeLater(old.folder)
    }

    private func dropNudges() {
        stopNudge()
        plain?.process?.terminate()
        if let folder = plain?.folder { removeLater(folder) }
        plain = nil
    }

    // pages may still be loading it
    private func removeLater(_ folder: URL) {
        queue.asyncAfter(deadline: .now() + 20) { try? FileManager.default.removeItem(at: folder) }
    }

    // MARK: - http

    private func receive(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [self] data, _, done, error in
            let all = earlier + (data ?? Data())
            guard error == nil, all.count < 1 << 18 else { return connection.cancel() }
            if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: all[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                var headers: [String: String] = [:]
                for line in head.dropFirst() {
                    let pair = line.split(separator: ":", maxSplits: 1)
                    if pair.count == 2 { headers[pair[0].lowercased()] = pair[1].trimmingCharacters(in: .whitespaces) }
                }
                let body = all[end.upperBound...]
                if body.count >= Int(headers["content-length"] ?? "") ?? 0 {
                    return answer(connection, head[0].components(separatedBy: " "), headers, Data(body))
                }
            }
            done ? connection.cancel() : receive(connection, all)
        }
    }

    private func answer(_ connection: NWConnection, _ request: [String], _ headers: [String: String], _ body: Data) {
        // other websites must not be able to reach the server through the browser
        let hosts = ["localhost:\(port)", "127.0.0.1:\(port)"]
        guard request.count >= 2, hosts.contains(headers["host"] ?? ""),
              headers["origin"].map({ hosts.map { "http://" + $0 }.contains($0) }) ?? true else {
            return send(connection, 403, "text/plain", Data("forbidden".utf8))
        }
        let path = request[1].components(separatedBy: "?")[0]
        switch (request[0], path) {
        case ("GET", "/state"):
            refresh()
            let report = shown.flatMap { try? JSONDecoder().decode(Report.self, from: Data(contentsOf: $0.folder.appendingPathComponent("report.json"))) }
            let state = State(building: stage, error: codeError ?? failure, base: report == nil ? nil : shown?.base, report: report,
                              code: code.values.reduce(0) { $0 + $1.timeIntervalSince1970 })
            send(connection, 200, "application/json", (try? JSONEncoder().encode(state)) ?? Data())
        case ("GET", "/folders"):
            let folders = Folders(current: project.folder.standardizedFileURL.path, top: modelTree(top))
            send(connection, 200, "application/json", (try? JSONEncoder().encode(folders)) ?? Data())
        case ("GET", "/file"):
            // any code file in the tree, shown read-only beside the model's own
            let asked = URLComponents(string: request[1])?.queryItems?.first { $0.name == "path" }?.value
            let file = asked.map { URL(fileURLWithPath: $0).standardizedFileURL }
            guard let file, !file.path.contains("/."), file.path.hasPrefix(top.standardizedFileURL.path + "/"), treeFiles.contains(file.pathExtension),
                  let text = try? String(contentsOf: file, encoding: .utf8) else {
                return send(connection, 404, "text/plain", Data("not found".utf8))
            }
            send(connection, 200, "text/plain; charset=utf-8", Data(text.utf8))
        case ("POST", "/open"):
            guard headers["content-type"] == "application/json", let path = try? JSONDecoder().decode([String: String].self, from: body)["path"],
                  isModel(URL(fileURLWithPath: path)), ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"] != nil else {
                return send(connection, 400, "text/plain", Data("not a model".utf8))
            }
            opening = URL(fileURLWithPath: path)
            send(connection, 200, "application/json", Data("{}".utf8))
            queue.asyncAfter(deadline: .now() + 0.2) { [self] in
                compiler?.terminate()
                child?.terminate()
                listener?.cancel()
            }
        case ("GET", "/code"):
            let files = code.keys.sorted().compactMap { name in
                (try? String(contentsOf: sources.appendingPathComponent(name), encoding: .utf8)).map { Source(name: name, text: $0) }
            }
            send(connection, 200, "application/json", (try? JSONEncoder().encode(files)) ?? Data())
        case ("POST", "/numbers"):
            guard headers["content-type"] == "application/json", let edits = try? JSONDecoder().decode([NumberEdit].self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            let done = change(edits)
            send(connection, done ? 200 : 409, "application/json", Data("{}".utf8))
        case ("POST", "/build"):
            guard headers["content-type"] == "application/json", let values = try? JSONDecoder().decode([String: Double].self, from: body) else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            rebuild(values)
            send(connection, 200, "application/json", Data("{}".utf8))
        case ("POST", "/nudge"):
            guard headers["content-type"] == "application/json", let key = try? JSONDecoder().decode([String].self, from: body).first else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            startNudge(key, connection)  // answers when both drafts are built
        case ("GET", _):
            serve(connection, path)
        default:
            send(connection, 404, "text/plain", Data("not found".utf8))
        }
    }

    private func serve(_ connection: NWConnection, _ path: String) {
        let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "stl": "model/stl", "step": "model/step", "json": "application/json"]
        let (base, rest): (URL, String)
        if path.hasPrefix("/out/") {
            (base, rest) = (project.folder.appendingPathComponent("out"), String(path.dropFirst(5)))
        } else if path.hasPrefix("/preview/") {
            (base, rest) = (previews, String(path.dropFirst(9)))
        } else {
            (base, rest) = (viewer, path == "/" ? "index.html" : String(path.dropFirst()))
        }
        let folder = base.standardizedFileURL  // the file is compared to it, both without /private
        let file = folder.appendingPathComponent(rest).standardizedFileURL
        guard !rest.contains(".."), !rest.contains("%"), file.path.hasPrefix(folder.path + "/"),
              let type = types[file.pathExtension], let data = try? Data(contentsOf: file) else {
            return send(connection, 404, "text/plain", Data("not found".utf8))
        }
        send(connection, 200, type, data)
    }

    private func send(_ connection: NWConnection, _ status: Int, _ type: String, _ data: Data) {
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(data.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + data, contentContext: .finalMessage, completion: .contentProcessed { _ in connection.cancel() })
    }
}

private struct Folders: Codable {
    let current: String
    let top: Folder?
}

extension Server {
    // c2c's start page takes the port, compiles the model and becomes its viewer
    fileprivate func switchTo(_ model: URL) -> Never {
        let command = ProcessInfo.processInfo.environment["CODE2CAD_COMMAND"]!
        let arguments = [command, "view", "--choose", "--from", top.path, "--open", model.path, "\(port)", "--no-open"]
        execv(command, arguments.map { strdup($0) } + [nil])
        print("FAILED: could not start \(command)")
        exit(1)
    }
}
