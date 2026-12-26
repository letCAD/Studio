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
    private var sources: [Int: any DispatchSourceProtocol] = [:]  // waiting for the other end
    private var waits = 0
    private var isCancelled = false, isClosed = false

    init(_ file: Int32) { self.file = file }
    deinit { if !isClosed { close(file) } }

    public func start(queue: DispatchQueue) { self.queue = queue }

    public func cancel() {
        queue?.async { [self] in
            isCancelled = true
            sources.values.forEach { $0.cancel() }
            closeWhenIdle()
        }
    }

    // what has arrived, once there is something. The next call gives what comes after it
    public func receive(minimumIncompleteLength: Int, maximumLength: Int, completion: @escaping @Sendable (Data?, ContentContext?, Bool, NWError?) -> Void) {
        queue?.async { [self] in
            wait(DispatchSource.makeReadSource(fileDescriptor: file, queue: queue)) { [self] in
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
                wait(DispatchSource.makeWriteSource(fileDescriptor: file, queue: queue)) { [self] in sending.go(on: file, done) }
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
    private func wait(_ source: any DispatchSourceProtocol, _ isDone: @escaping @Sendable () -> Bool) {
        guard !isCancelled else { return }
        waits += 1
        let id = waits
        sources[id] = source
        source.setEventHandler { [self] in if sources[id] != nil, isDone() { sources[id]?.cancel() } }
        source.setCancelHandler { [self] in
            sources[id] = nil
            closeWhenIdle()
        }
        source.resume()
    }

    // a file must stay open for as long as something waits for it
    private func closeWhenIdle() {
        guard isCancelled, sources.isEmpty, !isClosed else { return }
        isClosed = true
        close(file)
    }
}
