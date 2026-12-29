import Foundation

typealias Reply = @Sendable (Answer) -> Void

// how a request is answered: with what the function gives, or later. What it throws says why it wasn't done
enum Route {
    case now((Request) throws -> Answer)
    case later((Request, @escaping Reply) throws -> Void)
}

// finds the function for a request, see `routes` in Requests.swift
struct Router {
    private let routes: [String: Route]
    private let hosts: [String]
    private let files: (Request) throws -> Answer

    // files: answers any other GET
    init(_ routes: [String: Route], port: UInt16, files: @escaping (Request) throws -> Answer) {
        (self.routes, self.files) = (routes, files)
        hosts = ["localhost:\(port)", "127.0.0.1:\(port)"]
    }

    func answer(_ request: Request, _ reply: @escaping Reply) {
        guard isFromHere(request) else { return reply(.text("forbidden", status: 403)) }
        do {
            switch routes["\(request.method) \(request.path)"] {
            case .now(let answer): reply(try answer(request))
            case .later(let answer): try answer(request, reply)
            case nil where request.method == "GET": reply(try files(request))
            case nil: throw Refusal(.notFound, "not found")
            }
        } catch {
            reply(.refused(error))
        }
    }

    // other websites must not be able to reach the server through the browser
    private func isFromHere(_ request: Request) -> Bool {
        guard !request.target.isEmpty, hosts.contains(request.headers["host"] ?? "") else { return false }
        return request.headers["origin"].map { hosts.map { "http://" + $0 }.contains($0) } ?? true
    }
}
