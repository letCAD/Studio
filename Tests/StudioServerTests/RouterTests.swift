import StudioCore
import Foundation
import Testing
@testable import StudioServer

@Suite struct RouterTests {
    private func request(_ lines: String..., body: String = "") -> Request? {
        Request(Data((lines + ["", body]).joined(separator: "\r\n").utf8))
    }

    private func answer(_ request: Request?) throws -> Answer {
        final class Given: @unchecked Sendable { var answer: Answer? }
        let given = Given()
        let router = Router(
            [
                "GET /size": .now { .text($0.query("name") ?? "none") },
                "POST /size": .now { .json(try $0.json([String: Double].self)) },
                "POST /later": .later { _, reply in reply(.done()) },
                "POST /no": .now { _ in throw Refusal(.busy, "wait") },
            ], at: WebAddress(port: 80, site: nil), files: { .text("file " + $0.path) })
        router.answer(try #require(request)) { given.answer = $0 }
        return try #require(given.answer)
    }

    private func text(_ answer: Answer) -> String { String(decoding: answer.data, as: UTF8.self) }

    @Test func aRequestIsReadOnceItIsWhole() throws {
        #expect(request("POST /size HTTP/1.1", "Content-Length: 5", body: "1234") == nil)
        #expect(Request(Data("GET / HTTP/1.1\r\nHost: localhost".utf8)) == nil)
        let whole = try #require(request("POST /size?name=wall HTTP/1.1", "Content-Length: 5", "Host:  localhost:80 ", body: "12345"))
        #expect(whole.method == "POST" && whole.path == "/size" && whole.query("name") == "wall" && whole.headers["host"] == "localhost:80")
        #expect(whole.body == Data("12345".utf8))
    }

    @Test func eachPathHasItsFunction() throws {
        let host = "Host: localhost:80", json = "Content-Type: application/json"
        #expect(try text(answer(request("GET /size?name=wall HTTP/1.1", host))) == "wall")
        #expect(try text(answer(request("POST /size HTTP/1.1", host, json, body: #"{"wall":2}"#))) == #"{"wall":2}"#)
        #expect(try answer(request("POST /later HTTP/1.1", host)).status == 200)
        #expect(try text(answer(request("GET /viewer.js HTTP/1.1", host))) == "file /viewer.js")
        #expect(try answer(request("POST /viewer.js HTTP/1.1", host)).status == 404)
    }

    @Test func aRefusalSaysWhy() throws {
        let refused = try answer(request("POST /no HTTP/1.1", "Host: 127.0.0.1:80"))
        #expect(refused.status == 429 && text(refused) == "wait")
    }

    // a page of another website could otherwise change the code of the model that is open
    @Test func otherWebsitesAreRefused() throws {
        #expect(try answer(request("GET /size HTTP/1.1", "Host: evil.com")).status == 403)
        #expect(try answer(request("GET /size HTTP/1.1")).status == 403)
        #expect(try answer(request("GET /size HTTP/1.1", "Host: localhost:80", "Origin: http://evil.com")).status == 403)
        #expect(try answer(request("GET /size HTTP/1.1", "Host: localhost:80", "Origin: http://localhost:80")).status == 200)
        #expect(try answer(request("POST /size HTTP/1.1", "Host: localhost:80", "Content-Type: text/plain", body: #"{"wall":2}"#)).status == 400)
    }
}
