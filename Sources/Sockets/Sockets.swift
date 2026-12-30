import Foundation
import Glibc

// The few parts of Apple's Network that the viewer's server uses, over the system's sockets, for Linux. They have the same
// names, so the server is written once. Everything of a listener or a connection happens on the queue it was started with

public enum NWError: Error { case posix(POSIXErrorCode) }

public final class NWParameters {
    public static var tcp: NWParameters { NWParameters() }
    public var allowLocalEndpointReuse = false
    public var requiredLocalEndpoint: NWEndpoint?
}

public enum NWEndpoint {
    case hostPort(host: String, port: Port)
    public struct Port: Sendable {
        public let rawValue: UInt16
        public init?(rawValue: UInt16) { self.rawValue = rawValue }
    }
}

private func lastError() -> NWError { .posix(POSIXErrorCode(rawValue: errno) ?? .EIO) }

public final class NWListener: @unchecked Sendable {
    public enum State: Sendable { case setup, waiting(NWError), ready, failed(NWError), cancelled }

    public var newConnectionHandler: (@Sendable (NWConnection) -> Void)?
    public var stateUpdateHandler: (@Sendable (State) -> Void)?
    private let host: String, port: UInt16, reuse: Bool
    private var source: (any DispatchSourceRead)?

    public init(using parameters: NWParameters) throws {
        guard case .hostPort(let host, let port)? = parameters.requiredLocalEndpoint else { throw NWError.posix(.EINVAL) }
        (self.host, self.port, reuse) = (host, port.rawValue, parameters.allowLocalEndpointReuse)
    }

    public func start(queue: DispatchQueue) {
        queue.async { [self] in
            switch open() {
            case .failure(let error): stateUpdateHandler?(.failed(error))
            case .success(let file):
                let source = DispatchSource.makeReadSource(fileDescriptor: file, queue: queue)
                source.setEventHandler { [self] in
                    while true {
                        let accepted = accept(file, nil, nil)
                        if accepted < 0 { break }
                        _ = fcntl(accepted, F_SETFD, FD_CLOEXEC)  // not kept open by the compiler and the builds it starts
                        _ = fcntl(accepted, F_SETFL, O_NONBLOCK)
                        newConnectionHandler?(NWConnection(accepted))
                    }
                }
                source.setCancelHandler { [self] in
                    shutdown(file, Int32(SHUT_RDWR))  // a program that is being started has a copy, which would keep the port
                    close(file)
                    stateUpdateHandler?(.cancelled)  // the port is free now
                }
                self.source = source
                source.resume()
                stateUpdateHandler?(.ready)
            }
        }
    }

    public func cancel() {
        source?.cancel()
        source = nil
    }

    private func open() -> Result<Int32, NWError> {
        let file = socket(AF_INET, Int32(SOCK_STREAM.rawValue | SOCK_CLOEXEC.rawValue | SOCK_NONBLOCK.rawValue), 0)
        guard file >= 0 else { return .failure(lastError()) }
        var on: Int32 = reuse ? 1 : 0
        setsockopt(file, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr(host)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(file, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(file, SOMAXCONN) == 0 else {
            let error = lastError()
            close(file)
            return .failure(error)
        }
        return .success(file)
    }
}

public final class NWConnection: @unchecked Sendable {
    public enum ContentContext: Sendable { case finalMessage }
    public enum SendCompletion: Sendable { case contentProcessed(@Sendable (NWError?) -> Void) }

    private let file: Int32
    private var queue: DispatchQueue?
    private var isCancelled = false

    init(_ file: Int32) { self.file = file }
    deinit { if !isCancelled { close(file) } }  // waiting for the other end keeps this

    public func start(queue: DispatchQueue) { self.queue = queue }

    public func cancel() {
        queue?.async { [self] in
            guard !isCancelled else { return }
            isCancelled = true
            Waiter.shared.forget(file) { [file] in close(file) }
        }
    }

    // what has arrived, once there is something. The next call gives what comes after it
    public func receive(minimumIncompleteLength: Int, maximumLength: Int, completion: @escaping @Sendable (Data?, ContentContext?, Bool, NWError?) -> Void) {
        queue?.async { [self] in
            wait(for: POLLIN) { [self] in
                var bytes = [UInt8](repeating: 0, count: maximumLength)
                let count = recv(file, &bytes, maximumLength, 0)
                if count < 0, errno == EAGAIN || errno == EINTR { return false }
                let error = count < 0 ? lastError() : nil
                completion(count > 0 ? Data(bytes[..<count]) : nil, nil, count == 0, error)
                return true
            }
        }
    }

    public func send(content: Data, contentContext: ContentContext, completion: SendCompletion) {
        guard case .contentProcessed(let done) = completion else { return }
        queue?.async { [self] in
            if isCancelled { return done(.posix(.ECANCELED)) }
            let sending = Sending(content)
            if !sending.go(on: file, done) {
                wait(for: POLLOUT) { [self] in sending.go(on: file, done) }
            }
        }
    }

    private final class Sending: @unchecked Sendable {
        private let content: Data
        private var sent = 0
        init(_ content: Data) { self.content = content }

        // false when the other end has to take some of it first
        func go(on file: Int32, _ done: (NWError?) -> Void) -> Bool {
            while sent < content.count {
                let count = content.withUnsafeBytes { Glibc.send(file, $0.baseAddress! + sent, content.count - sent, Int32(MSG_NOSIGNAL)) }
                if count >= 0 {
                    sent += count
                } else if errno == EAGAIN {
                    return false
                } else if errno != EINTR {
                    done(lastError())
                    return true
                }
            }
            done(nil)
            return true
        }
    }

    // asks again each time the other end did something, until it is done
    private func wait(for events: Int32, _ isDone: @escaping @Sendable () -> Bool) {
        guard !isCancelled else { return }
        Waiter.shared.wait(file, Int16(events)) { [self] in
            queue?.async { [self] in
                if !isCancelled, !isDone() { wait(for: events, isDone) }
            }
        }
    }
}

// Tells when a connection has something to read or room to write, once each time it is asked, for all of them on one
// thread. Not with DispatchSources: when the other end hangs up, Swift 6.4 on Linux can use memory that it freed, which
// stops the server. Its next version doesn't have that code anymore
private final class Waiter: @unchecked Sendable {
    static let shared = Waiter()
    private struct Key: Hashable { let file: Int32, events: Int16 }
    private struct Wait { let key: Key, ready: @Sendable () -> Void }
    private let lock = NSLock()
    private var waits: [Wait] = []
    private var forgotten: [@Sendable () -> Void] = []
    private let bell: Int32, button: Int32  // a pipe: a byte in it ends the poll that is under way

    private init() {
        var ends: [Int32] = [-1, -1]
        precondition(pipe(&ends) == 0, "no pipe for the connections")
        for end in ends {
            _ = fcntl(end, F_SETFD, FD_CLOEXEC)
            _ = fcntl(end, F_SETFL, O_NONBLOCK)
        }
        (bell, button) = (ends[0], ends[1])
        Thread.detachNewThread { [self] in while true { turn() } }
    }

    func wait(_ file: Int32, _ events: Int16, _ ready: @escaping @Sendable () -> Void) {
        lock.withLock { waits.append(Wait(key: Key(file: file, events: events), ready: ready)) }
        ring()
    }

    // closed: when nothing looks at the file anymore, so it can be closed
    func forget(_ file: Int32, _ closed: @escaping @Sendable () -> Void) {
        lock.withLock {
            waits.removeAll { $0.key.file == file }
            forgotten.append(closed)
        }
        ring()
    }

    // a pipe that is full has rung already
    private func ring() {
        var byte: UInt8 = 1
        _ = write(button, &byte, 1)
    }

    private func turn() {
        let (asked, closing) = lock.withLock {
            defer { forgotten = [] }
            return (waits, forgotten)
        }
        closing.forEach { $0() }
        var files = [pollfd(fd: bell, events: Int16(POLLIN), revents: 0)] + asked.map { pollfd(fd: $0.key.file, events: $0.key.events, revents: 0) }
        guard poll(&files, nfds_t(files.count), -1) > 0 else { return }
        if files[0].revents != 0 {
            var rings = [UInt8](repeating: 0, count: 1024)
            _ = read(bell, &rings, rings.count)
        }
        // an error or a hangup counts too: the next read or write says what it is
        let happened = Set(files.dropFirst().filter { $0.revents != 0 }.map { Key(file: $0.fd, events: $0.events) })
        guard !happened.isEmpty else { return }
        let ready = lock.withLock {
            let ready = waits.filter { happened.contains($0.key) }
            waits.removeAll { happened.contains($0.key) }
            return ready
        }
        ready.forEach { $0.ready() }
    }
}
