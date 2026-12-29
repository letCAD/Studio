#if canImport(FoundationNetworking)
import Foundation
import FoundationNetworking

// URLSession's `bytes(for:)`, which Linux doesn't have: one request, whose answer is read as it arrives. Never on to
// another address: the key would go along
final class Arriving: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    struct Bytes: AsyncSequence {
        typealias Element = UInt8
        let pieces: AsyncThrowingStream<Data, any Error>

        struct AsyncIterator: AsyncIteratorProtocol {
            var pieces: AsyncThrowingStream<Data, any Error>.Iterator
            var piece = Data(), at = 0
            mutating func next() async throws -> UInt8? {
                while at == piece.count {
                    guard let more = try await pieces.next() else { return nil }
                    (piece, at) = (Data(more), 0)
                }
                defer { at += 1 }
                return piece[at]
            }
        }
        func makeAsyncIterator() -> AsyncIterator { AsyncIterator(pieces: pieces.makeAsyncIterator()) }

        // without the empty ones, as Apple's
        var lines: AsyncThrowingStream<String, any Error> {
            var bytes = makeAsyncIterator()
            return AsyncThrowingStream {
                var line: [UInt8] = []
                while let byte = try await bytes.next() {
                    if byte != 10 && byte != 13 { line.append(byte) } else if !line.isEmpty { return String(decoding: line, as: UTF8.self) }
                }
                return line.isEmpty ? nil : String(decoding: line, as: UTF8.self)
            }
        }
    }

    private let lock = NSLock()
    private var session: URLSession?
    private var isStopped = false  // a session that is stopped can't be asked for anything: that ends the whole program
    private var answer: CheckedContinuation<URLResponse, any Error>?
    private let pieces: AsyncThrowingStream<Data, any Error>, arrived: AsyncThrowingStream<Data, any Error>.Continuation

    override init() {
        (pieces, arrived) = AsyncThrowingStream.makeStream()
        super.init()
        session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
    }

    func bytes(for request: URLRequest) async throws -> (Bytes, URLResponse) {
        let response = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiting in
                let isAsked = lock.withLock {
                    guard !isStopped else { return false }
                    answer = waiting
                    session?.dataTask(with: request).resume()
                    return true
                }
                if !isAsked { waiting.resume(throwing: URLError(.cancelled)) }
            }
        } onCancel: { invalidateAndCancel() }
        return (Bytes(pieces: pieces), response)
    }

    func invalidateAndCancel() {
        lock.withLock {
            isStopped = true
            session?.invalidateAndCancel()
        }
        finish(URLError(.cancelled))  // a session that never started a request says nothing
    }

    private func finish(_ error: (any Error)?) {
        let waiting = lock.withLock { defer { answer = nil }; return answer }
        waiting?.resume(throwing: error ?? URLError(.badServerResponse))
        arrived.finish(throwing: error)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let waiting = lock.withLock { defer { answer = nil }; return answer }
        waiting?.resume(returning: response)
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) { arrived.yield(data) }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) { finish(error) }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
#endif
