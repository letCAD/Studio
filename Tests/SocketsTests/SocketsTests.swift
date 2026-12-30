import Foundation
import FoundationNetworking
import Sockets
import Testing
@testable import StudioCore

// The server's sockets and the reading of an AI's reply, which Linux has of its own. Each test listens on a port of its own
@Suite(.timeLimit(.minutes(1))) struct SocketsTests {
    private let queue = DispatchQueue(label: "test")

    private func listener(_ port: UInt16) throws -> NWListener {
        let options = NWParameters.tcp
        options.allowLocalEndpointReuse = true
        options.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        return try NWListener(using: options)
    }

    // answers each request with what `reply` makes of its first line, in pieces with a pause between them
    private func serving(_ port: UInt16, _ reply: @escaping @Sendable (String) -> [Data]) async throws -> NWListener {
        let listener = try listener(port)
        listener.newConnectionHandler = { [queue] connection in
            connection.start(queue: queue)
            @Sendable func read(_ earlier: Data) {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, done, error in
                    let all = earlier + (data ?? Data())
                    if done || error != nil { return connection.cancel() }
                    guard let end = all.range(of: Data("\r\n\r\n".utf8)) else { return read(all) }
                    let head = String(decoding: all[..<end.lowerBound], as: UTF8.self)
                    let length = head.firstMatch(of: /(?i)content-length: (\d+)/).flatMap { Int($0.1) } ?? 0
                    guard all.count - end.upperBound >= length else { return read(all) }
                    @Sendable func write(_ pieces: ArraySlice<Data>) {
                        guard let first = pieces.first else { return connection.cancel() }
                        connection.send(content: first, contentContext: .finalMessage, completion: .contentProcessed { _ in
                            queue.asyncAfter(deadline: .now() + 0.05) { write(pieces.dropFirst()) }
                        })
                    }
                    write(reply(head.components(separatedBy: "\r\n")[0])[...])
                }
            }
            read(Data())
        }
        try await state(of: listener) { if case .ready = $0 { true } else { false } } after: { $0.start(queue: queue) }
        return listener
    }

    // waits until it says so
    private func state(of listener: NWListener, _ wanted: @escaping @Sendable (NWListener.State) -> Bool, after: (NWListener) -> Void) async throws {
        let (states, said) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { said.yield($0) }
        after(listener)
        for await state in states {
            if wanted(state) { return }
            if case .failed(let error) = state { throw error }
        }
    }

    private static func answer(_ status: String, _ headers: String, _ body: Data) -> Data {
        Data("HTTP/1.1 \(status)\r\n\(headers)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8) + body
    }

    @Test func aModelLargerThanTheSocketTakesAtOnce() async throws {
        let body = Data((0..<8_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })
        let listener = try await serving(18811) { _ in [Self.answer("200 OK", "Content-Type: model/stl", body)] }
        defer { listener.cancel() }
        try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<8 { group.addTask { try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:18811/")!).0 == body } }
            for try await same in group { #expect(same) }
        }
    }

    @Test func thePortIsFreeAgainOnceItSaysSo() async throws {
        let first = try await serving(18812) { _ in [] }
        let second = try listener(18812)
        await #expect(throws: NWError.self) { try await state(of: second, { _ in false }) { $0.start(queue: queue) } }
        try await state(of: first) { if case .cancelled = $0 { true } else { false } } after: { $0.cancel() }
        try await serving(18812) { _ in [] }.cancel()
    }

    // a program that is being started has a copy of every open socket for a moment
    @Test func thePortIsFreeAgainWhileProgramsStart() async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                group.addTask {
                    while !Task.isCancelled {
                        let process = Process()
                        process.executableURL = URL(fileURLWithPath: "/bin/true")
                        try process.run()
                        process.waitUntilExit()
                    }
                }
            }
            for _ in 0..<1000 {
                let listener = try await serving(18820) { _ in [] }
                try await state(of: listener) { if case .cancelled = $0 { true } else { false } } after: { $0.cancel() }
            }
            group.cancelAll()
        }
    }

    // a page that is closed while it loads the model: each hangs up before it has read all of it
    @Test func othersCanHangUpInTheMiddle() async throws {
        let body = Data(count: 3_000_000)
        let listener = try await serving(18816) { _ in [Self.answer("200 OK", "Content-Type: model/stl", body)] }
        defer { listener.cancel() }
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask {
                    for _ in 0..<100 {
                        let file = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
                        var address = sockaddr_in()
                        address.sin_family = sa_family_t(AF_INET)
                        address.sin_port = UInt16(18816).bigEndian
                        address.sin_addr.s_addr = inet_addr("127.0.0.1")
                        _ = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(file, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
                        _ = write(file, "GET / HTTP/1.1\r\n\r\n", 18)
                        var some = [UInt8](repeating: 0, count: 1000)
                        _ = read(file, &some, some.count)
                        close(file)
                    }
                }
            }
        }
        #expect(try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:18816/")!).0 == body)
    }

    // MARK: - what a program writes

    @Test func everythingAProgramWritesArrives() async throws {
        for _ in 0..<50 {
            let process = Process(), output = Pipe(), got = Got()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "echo first; echo last"]
            process.standardOutput = output
            try process.run()
            reading(output) { got.add($0) }
            process.waitUntilExit()
            for _ in 0..<100 where got.text != "first\nlast\n" { try await Task.sleep(for: .milliseconds(10)) }
            #expect(got.text == "first\nlast\n")
        }
    }

    private final class Got: @unchecked Sendable {
        private let lock = NSLock()
        private var all = Data()
        var text: String { lock.withLock { String(decoding: all, as: UTF8.self) } }
        func add(_ data: Data) { lock.withLock { all += data } }
    }

    // MARK: - an AI's reply

    private func asking(_ port: UInt16) -> Asking {
        let provider = AskProvider(id: "other", name: "Test", address: "http://127.0.0.1:\(port)/v1", style: .chat, model: "test")
        let nowhere = URL(fileURLWithPath: "/nowhere")
        return Asking(provider: provider, key: "secret", instructions: "", check: AskCheck(Project(root: nowhere, folder: nowhere, sources: nowhere, module: "x"), code2cad: nowhere), parts: false, named: nil, folder: "", scratch: nowhere)
    }

    @Test func aReplyIsReadAsItArrives() async throws {
        let words = ["A ", "round ", "lid, 40 ", "mm: é"]
        let listener = try await serving(18813) { _ in
            let events = words.map { "data: {\"choices\":[{\"delta\":{\"content\":\"\($0)\"}}]}\n\n" } + ["data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\ndata: [DONE]\n\n"]
            // cut in the middle of a letter too
            let all = Data(events.joined().utf8), pieces = stride(from: 0, to: all.count, by: 41).map { Data(all[$0..<min($0 + 41, all.count)]) }
            return [Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n".utf8)] + pieces
        }
        defer { listener.cancel() }
        #expect(try await asking(18813).write([.init(.user, "a lid")]) { _, _ in }.text == words.joined())
    }

    @Test func theKeyNeverGoesOnToAnotherAddress() async throws {
        let asked = Asked()
        let listener = try await serving(18814) { line in
            asked.add(line)
            return [Self.answer("307 Temporary Redirect", "Location: http://127.0.0.1:18814/elsewhere", Data())]
        }
        defer { listener.cancel() }
        await #expect(throws: (any Error).self) { try await asking(18814).write([.init(.user, "a lid")]) { _, _ in } }
        _ = try? await Asking.send(URLRequest(url: URL(string: "http://127.0.0.1:18814/v1/models")!))
        #expect(asked.lines.count == 2 && !asked.lines.contains { $0.contains("elsewhere") }, "\(asked.lines)")
    }

    @Test func aReplyCanBeStopped() async throws {
        let listener = try await serving(18815) { _ in
            [Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n".utf8)] + Array(repeating: Data(": wait\n\n".utf8), count: 600)
        }
        defer { listener.cancel() }
        let start = ContinuousClock.now
        let task = Task { try await asking(18815).write([.init(.user, "a lid")]) { _, _ in } }
        try await Task.sleep(for: .milliseconds(400))
        task.cancel()
        await #expect(throws: (any Error).self) { try await task.value }
        #expect(start.duration(to: .now) < .seconds(5))
    }

    @Test func aReplyCanBeStoppedBeforeItIsAskedFor() async throws {
        for _ in 0..<200 {
            let task = Task { try await asking(18817).write([.init(.user, "a lid")]) { _, _ in } }
            task.cancel()
            await #expect(throws: (any Error).self) { try await task.value }
        }
    }

    // stopped at any moment, also just as it finishes: Foundation could end the whole program then
    @Test func aRequestCanBeStoppedAsItFinishes() async throws {
        let listener = try await serving(18818) { _ in [Self.answer("200 OK", "Content-Type: application/json", Data("{}".utf8))] }
        defer { listener.cancel() }
        let request = URLRequest(url: URL(string: "http://127.0.0.1:18818/v1/models")!)
        for i in 0..<300 {
            let task = Task { try await Asking.send(request).0 }
            try await Task.sleep(for: .microseconds(i * 10))
            task.cancel()
            _ = try? await task.value
        }
        #expect(try await Asking.send(request).0 == Data("{}".utf8))
    }

    private final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var lines: [String] { lock.withLock { all } }
        func add(_ line: String) { lock.withLock { all.append(line) } }
    }
}
