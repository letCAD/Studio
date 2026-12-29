import Foundation
#if canImport(Network)
    import Network
#else
    import Sockets
#endif

// one request, whole
struct Request {
    let method, target: String  // the target with its query
    let headers: [String: String]
    let body: Data

    var path: String { target.components(separatedBy: "?")[0] }

    func query(_ name: String) -> String? { URLComponents(string: target)?.queryItems?.first { $0.name == name }?.value }

    // Everything that changes something has to say it is JSON: a page of another website can't, without asking this server first
    func needJSON() throws {
        guard headers["content-type"] == "application/json" else { throw Self.bad }
    }

    func json<Content: Decodable>(_ type: Content.Type = Content.self) throws -> Content {
        try needJSON()
        return try decoded()
    }

    func decoded<Content: Decodable>(_ type: Content.Type = Content.self) throws -> Content {
        guard let content = try? JSONDecoder().decode(type, from: body) else { throw Self.bad }
        return content
    }

    // the one text in the body: {"part": "lid"}
    func json(_ key: String) throws -> String {
        guard let text = try json([String: String].self)[key] else { throw Self.bad }
        return text
    }

    static let bad = Refusal(.badRequest, "bad request")
}

struct Answer {
    var status = 200
    let type: String
    let data: Data

    static func json(_ content: some Encodable) -> Answer { .json(data: (try? JSONEncoder().encode(content)) ?? Data()) }
    static func json(data: Data) -> Answer { Answer(type: "application/json", data: data) }
    static func text(_ text: String, status: Int = 200) -> Answer { Answer(status: status, type: "text/plain; charset=utf-8", data: Data(text.utf8)) }

    // there is nothing to say but whether it was done
    static func done(_ done: Bool = true) -> Answer { Answer(status: done ? 200 : 409, type: "application/json", data: Data("{}".utf8)) }

    static func refused(_ error: any Error) -> Answer {
        guard let refusal = error as? Refusal else { return .text("\(error)", status: 409) }
        return .text(refusal.text, status: refusal.status)
    }
}

extension Refusal {
    fileprivate var status: Int {
        switch reason {
        case .badRequest: 400
        case .notFound: 404
        case .notNow: 409
        case .impossible: 422
        case .busy: 429
        case .broken: 500
        case .unavailable: 503
        }
    }
}

extension NWConnection {
    // the request, once all of it is there
    func readRequest(_ earlier: Data = Data(), _ done: @escaping @Sendable (Request) -> Void) {
        receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [self] data, _, isLast, error in
            let all = earlier + (data ?? Data())
            guard error == nil, all.count < 1 << 20 else { return cancel() }  // a whole file and its earlier text
            if let request = Request(all) {
                done(request)
            } else if isLast {
                cancel()
            } else {
                readRequest(all, done)
            }
        }
    }

    func send(_ answer: Answer) {
        let head = [
            "HTTP/1.1 \(answer.status) \(answer.status == 200 ? "OK" : "Error")", "Content-Type: \(answer.type)", "Content-Length: \(answer.data.count)",
            "Cache-Control: no-store", "Connection: close", "", "",
        ].joined(separator: "\r\n")
        send(content: Data(head.utf8) + answer.data, contentContext: .finalMessage, completion: .contentProcessed { _ in self.cancel() })
    }
}

extension Request {
    // nil while some of it is still to come
    init?(_ data: Data) {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        var headers: [String: String] = [:]
        for line in head.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2 { headers[pair[0].lowercased()] = pair[1].trimmingCharacters(in: .whitespaces) }
        }
        let body = data[end.upperBound...], first = head[0].components(separatedBy: " ")
        guard body.count >= Int(headers["content-length"] ?? "") ?? 0 else { return nil }
        (method, target) = (first[0], first.count > 1 ? first[1] : "")
        (self.headers, self.body) = (headers, Data(body))
    }
}
