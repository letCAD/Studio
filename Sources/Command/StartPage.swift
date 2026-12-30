import StudioCore
import Foundation
import Thumbnails
#if canImport(Network)
import Network
#else
import Sockets
#endif

// the page shown when c2c is started outside a project: pick one, compile it, then become its viewer on the same port
final class StartPage: @unchecked Sendable {
    private struct State: Codable {
        let recent: [Recent.Item]
        let top: Folder?  // the folder opened, when it holds several models
        let opening: String?
        let error: String?
        let examples: [NewProject.Example]
        let saved: String  // where new projects and copies of the examples go
        let name: String  // a free one for a new project
    }

    private let queue = DispatchQueue(label: "code2cad.start")
    private let code2cad: URL
    private let port: UInt16
    private let open: Bool
    private let viewer, examples: URL
    private var listener: NWListener?
    private let patience: Date  // the port was this process's own before: it is waited for until then, not given up
    private var opening: Project?  // being compiled
    private var ready: ReadyExamples.Example?  // that one needs no compile
    private var changed = false  // nor does that one yet: its viewer does it, with the last model to look at
    private var uncompiled: URL?  // nor that one, which has a prebuilt folder to look at
    private var error: String?
    private var top: URL?  // the folder opened, whose models are offered
    private let first: String?
    private lazy var recent = NewProject.recent(code2cad: code2cad)

    init(code2cad: URL, port: UInt16, open: Bool, from: URL? = nil, first: String? = nil, keeps: Bool = false) {
        patience = keeps ? Date() + 10 : .distantPast
        (self.code2cad, self.port, self.open, self.first) = (code2cad, port, open, first)
        examples = code2cad.appendingPathComponent("Examples").standardizedFileURL
        // Studio's own examples have their pictures, which open as copies. The app's icon asks for that folder
        top = from.map(\.standardizedFileURL).flatMap { [examples] in $0.path == examples.path ? nil : $0 }
        viewer = code2cad.appendingPathComponent("Sources/StudioServer/viewer").standardizedFileURL
    }

    func run() throws -> Never {
        try listen()
        dispatchMain()
    }

    private func listen() throws {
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
                print("Choose a project: http://localhost:\(port)  (Ctrl+C to stop)")
                flushPrinted()
                if open { Desktop.browse("http://localhost:\(port)") }
                if let first { start(first, nil) }
                // for the next one opened, if the install couldn't, or Studio was updated without it
                DispatchQueue.global(qos: .utility).async { [code2cad] in ReadyExamples.fetch(code2cad: code2cad) }
            case .failed(.posix(.EADDRINUSE)) where Date() < patience, .waiting(.posix(.EADDRINUSE)) where Date() < patience:
                self.listener?.stateUpdateHandler = nil
                self.listener?.cancel()
                queue.asyncAfter(deadline: .now() + 0.2) { [self] in
                    do { try listen() } catch { print("FAILED: port \(port), \(error)"); exit(1) }
                }
            case .failed(.posix(.EADDRINUSE)), .waiting(.posix(.EADDRINUSE)):
                print("Port \(port) is in use, try letcad \(port + 1)")
                exit(1)
            case .failed(let error): print("FAILED: port \(port), \(error)"); exit(1)
            case .cancelled:  // the port is free now
                if let top, isInside(opening!.folder, top) { setenv("CODE2CAD_TOP", top.path, 1) } else { unsetenv("CODE2CAD_TOP") }
                startRunner(opening!, ["view", "\(port)", "--no-open", keepPort] + (changed ? [CompiledCode.changedFlag] : []), ready: ready, viewer: uncompiled)
            default: break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func state() -> State {
        State(recent: recent, top: top.flatMap { modelTree($0) }, opening: opening?.folder.lastPathComponent, error: error,
              examples: NewProject.examples(in: examples), saved: NewProject.short(NewProject.folder), name: NewProject.freeName())
    }

    private func pick(_ connection: NWConnection) {
        DispatchQueue.global().async { [self] in
            send(connection, 200, "application/json", (try? JSONEncoder().encode(chooseFolder())) ?? Data())
        }
    }

    // a project made on this click, a copy of an example or a new one, and opened
    private func start(_ connection: NWConnection, making: () throws -> URL) {
        guard opening == nil else { return send(connection, 409, "text/plain", Data("Already opening a project".utf8)) }
        do { start(try making().path, connection) } catch { send(connection, 422, "text/plain", Data("\((error as? NewProject.Problem)?.description ?? error.localizedDescription)".utf8)) }
    }

    // connection is nil for the model given on the command line, whose page asks /launch
    private func start(_ path: String, _ connection: NWConnection?) {
        let reply = { (status: Int, type: String, data: Data) in if let connection { self.send(connection, status, type, data) } }
        guard opening == nil else { return reply(409, "text/plain", Data("Already opening a project".utf8)) }
        let given = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        let project: Project
        do {
            guard let found = try modelToOpen(given) else {
                error = "No Swift package with a model in or above \(given.path)"
                return reply(422, "text/plain", Data(error!.utf8))
            }
            project = found.project
            if let above = found.top { top = above }
        } catch {
            self.error = "\(error)"
            return reply(422, "text/plain", Data("\(error)".utf8))
        }
        if let above = top, !isInside(project.folder, above) { top = nil }
        opening = project
        error = nil
        reply(200, "application/json", (try? JSONEncoder().encode(["name": project.folder.lastPathComponent])) ?? Data())
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("c2c-\(UUID().uuidString).txt")
        DispatchQueue.global().async { [self] in
            if let found = ReadyExamples.example(for: project, code2cad: code2cad) {
                return queue.async { [self] in
                    ready = found
                    listener?.cancel()
                }
            }
            switch CompiledCode.state(of: project, code2cad: code2cad) {
            case .same: return queue.async { [self] in listener?.cancel() }
            case .changed:
                return queue.async { [self] in
                    changed = true
                    listener?.cancel()
                }
            case .unknown:
                guard let found = Prebuilt.viewer(for: project, code2cad: code2cad) else { break }
                return queue.async { [self] in
                    uncompiled = found
                    listener?.cancel()
                }
            }
            let done = (try? compile(project, code2cad: code2cad, log: log)) ?? false
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            try? FileManager.default.removeItem(at: log)
            queue.async { [self] in
                guard done else {
                    error = firstError(text)
                    opening = nil
                    return
                }
                listener?.cancel()
            }
        }
    }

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
        // other websites must not be able to reach the server through the browser, it compiles and runs code
        let hosts = ["localhost:\(port)", "127.0.0.1:\(port)"]
        guard request.count >= 2, hosts.contains(headers["host"] ?? ""),
              headers["origin"].map({ hosts.map { "http://" + $0 }.contains($0) }) ?? true else {
            return send(connection, 403, "text/plain", Data("forbidden".utf8))
        }
        let path = request[1].components(separatedBy: "?")[0]
        let json = headers["content-type"] == "application/json"
        switch (request[0], path) {
        case ("GET", "/launch"):
            send(connection, 200, "application/json", (try? JSONEncoder().encode(state())) ?? Data())
        case ("POST", "/launch/pick") where json:
            pick(connection)
        case ("POST", "/launch/open") where json:
            guard let asked = try? JSONDecoder().decode([String: String].self, from: body), let given = asked["path"] else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            if opening == nil, let from = asked["top"] { top = URL(fileURLWithPath: from).standardizedFileURL }  // the viewer goes back to what it showed
            start(given, connection)
        case ("POST", "/launch/example") where json:
            let asked = (try? JSONDecoder().decode([String: String].self, from: body))?["name"]
            guard let name = NewProject.examples(in: examples).first(where: { $0.name == asked })?.name else {
                return send(connection, 404, "text/plain", Data("There is no such example".utf8))
            }
            start(connection) { try NewProject.copy(of: examples.appendingPathComponent(name)) }
        case ("POST", "/launch/new") where json:
            let name = (try? JSONDecoder().decode([String: String].self, from: body))?["name"] ?? ""
            start(connection) { try NewProject.create(name) }
        case ("GET", "/thumbnail"):
            Thumbnail.answer(request[1], under: top) { [self] png in
                send(connection, png == nil ? 404 : 200, png == nil ? "text/plain" : "image/png", png ?? Data("no picture".utf8))
            }
        case ("GET", _):
            let name = path == "/" ? "open.html" : String(path.dropFirst())
            let types = ["html": "text/html", "js": "text/javascript", "css": "text/css", "png": "image/png"]
            let file = viewer.appendingPathComponent(name).standardizedFileURL
            let known = ["open.html", "open.js", "tree.js", "theme.js", "style.css"].contains(name) || NewProject.examples(in: examples).contains { name == "examples/\($0.name).png" }
            guard known, let type = types[file.pathExtension], let data = try? Data(contentsOf: file) else {
                return send(connection, 404, "text/plain", Data("not found".utf8))
            }
            send(connection, 200, type, data)
        default:
            send(connection, 404, "text/plain", Data("not found".utf8))
        }
    }

    private func send(_ connection: NWConnection, _ status: Int, _ type: String, _ data: Data) {
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(data.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + data, contentContext: .finalMessage, completion: .contentProcessed { _ in connection.cancel() })
    }
}
