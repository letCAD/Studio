import Code2CADCore
import Foundation
import Network

// the page shown when c2c is started outside a project: pick one, compile it, then become its viewer on the same port
final class StartPage: @unchecked Sendable {
    private struct State: Codable {
        struct Item: Codable { let name, path: String }
        let recent: [Item]
        let top: Folder?  // the folder opened, when it holds several models
        let opening: String?
        let error: String?
    }

    private let queue = DispatchQueue(label: "code2cad.start")
    private let code2cad: URL
    private let port: UInt16
    private let open: Bool
    private let viewer: URL
    private var listener: NWListener?
    private let patience: Date  // the port was this process's own before: it is waited for until then, not given up
    private var opening: Project?  // being compiled
    private var error: String?
    private var top: URL?  // the folder opened, whose models are offered
    private let first: String?

    init(code2cad: URL, port: UInt16, open: Bool, from: URL? = nil, first: String? = nil, keeps: Bool = false) {
        patience = keeps ? Date() + 10 : .distantPast
        (self.code2cad, self.port, self.open, self.first) = (code2cad, port, open, first)
        top = from?.standardizedFileURL
        viewer = code2cad.appendingPathComponent("Sources/Code2CAD/viewer").standardizedFileURL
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
                fflush(stdout)
                if open { run("/usr/bin/open", ["http://localhost:\(port)"]) }
                if let first { start(first, nil) }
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
                if let top, opening!.folder.standardizedFileURL.path.hasPrefix(top.path + "/") { setenv("CODE2CAD_TOP", top.path, 1) } else { unsetenv("CODE2CAD_TOP") }
                startRunner(opening!, ["view", "\(port)", "--no-open", keepPort])
            default: break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    @discardableResult
    private func run(_ tool: String, _ arguments: [String]) -> String? {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil
    }

    private func state() -> State {
        State(recent: Recent.list().map { .init(name: $0.lastPathComponent, path: $0.path) }, top: top.flatMap { modelTree($0) }, opening: opening?.module, error: error)
    }

    // the Mac's own folder picker, in front of the browser
    private func pick(_ connection: NWConnection) {
        DispatchQueue.global().async { [self] in
            let path = run("/usr/bin/osascript", ["-e", "activate", "-e", "POSIX path of (choose folder with prompt \"Choose a project folder\")"])
            send(connection, 200, "application/json", (try? JSONEncoder().encode(["path": path])) ?? Data())
        }
    }

    // connection is nil for the model given on the command line, whose page asks /launch
    private func start(_ path: String, _ connection: NWConnection?) {
        let reply = { (status: Int, type: String, data: Data) in if let connection { self.send(connection, status, type, data) } }
        guard opening == nil else { return reply(409, "text/plain", Data("Already opening a project".utf8)) }
        let given = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
        // a folder above several models: the one used last opens, the viewer's tree shows the others
        var target = given
        if !isModel(given), (try? Project.locate(given)) == nil, let tree = modelTree(given) {
            let paths = models(in: tree).map(\.path)
            let recent = Recent.list().map(\.standardizedFileURL.path).first { paths.contains($0) }
            if let pick = recent ?? paths.first {
                top = given
                target = URL(fileURLWithPath: pick)
            }
        }
        let project: Project
        do {
            guard let found = try Project.locate(target) else {
                error = "No Swift package with a model in or above \(given.path)"
                return reply(422, "text/plain", Data(error!.utf8))
            }
            project = found
        } catch {
            self.error = "\(error)"
            return reply(422, "text/plain", Data("\(error)".utf8))
        }
        if top == nil || !project.folder.standardizedFileURL.path.hasPrefix(top!.path + "/") { top = nil }
        opening = project
        error = nil
        reply(200, "application/json", (try? JSONEncoder().encode(["name": project.module])) ?? Data())
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("c2c-\(UUID().uuidString).txt")
        DispatchQueue.global().async { [self] in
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
            guard let given = try? JSONDecoder().decode([String: String].self, from: body)["path"] else {
                return send(connection, 400, "text/plain", Data("bad request".utf8))
            }
            start(given, connection)
        case ("GET", _):
            let name = path == "/" ? "open.html" : String(path.dropFirst())
            let types = ["html": "text/html", "js": "text/javascript", "css": "text/css"]
            let file = viewer.appendingPathComponent(name).standardizedFileURL
            guard ["open.html", "open.js", "tree.js", "style.css"].contains(name), let type = types[file.pathExtension], let data = try? Data(contentsOf: file) else {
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
