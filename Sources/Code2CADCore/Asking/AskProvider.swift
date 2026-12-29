import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Whose language model writes the code when a part is described in words. The person brings their own key
public struct AskProvider: Codable, Sendable, Equatable {
    // how it is asked: OpenAI's Responses, which xAI and OpenRouter take too, Anthropic's Messages, or the older Chat
    // Completions that nearly everything else understands
    public enum Style: String, Codable, Sendable { case responses, messages, chat }
    // how long it thinks before it writes. Left to themselves, some take many minutes over a cup
    public enum Thinking: String, Codable, Sendable, CaseIterable {
        case low, medium, high
        public var minutes: Int { switch self { case .low: 3; case .medium: 6; case .high: 15 } }  // for one answer, then Studio stops
    }
    public struct Message: Sendable, Equatable {
        public enum Role: String, Sendable { case user, assistant }
        public var role: Role
        public var text: String
        public init(_ role: Role, _ text: String) { (self.role, self.text) = (role, text) }
    }
    public struct Reply: Sendable, Equatable {
        public var text: String
        public var tokensIn = 0, tokensOut = 0
    }

    public var id, name: String
    public var address: String  // up to /v1
    public var style: Style
    public var model: String  // to start with; the settings list what the key can use
    public var keys: String?  // the page where a key is made

    public static let own = "other"  // any address, such as a model on this Mac

    // addresses and models from each one's documentation in December 2026
    public static let all: [AskProvider] = [
        .init(id: "xai", name: "xAI", address: "https://api.grok.com/v1", style: .responses, model: "grok-4.7", keys: "https://console.x.ai"),
        .init(id: "openai", name: "OpenAI", address: "https://api.openai.com/v1", style: .responses, model: "gpt-6.2-sol", keys: "https://platform.openai.com/api-keys"),
        .init(id: "anthropic", name: "Anthropic", address: "https://api.anthropic.com/v1", style: .messages, model: "claude-opus-5-6", keys: "https://platform.claude.com/settings/keys"),
        .init(id: "google", name: "Google Gemini", address: "https://generativelanguage.googleapis.com/v1beta/openai", style: .chat, model: "gemini-4-neon", keys: "https://aistudio.google.com/apikey"),
        .init(id: "openrouter", name: "OpenRouter", address: "https://openrouter.ai/api/v1", style: .responses, model: "~x-ai/grok-latest", keys: "https://openrouter.ai/settings/keys"),
        .init(id: own, name: "Another address", address: "http://localhost:11434/v1", style: .chat, model: "", keys: nil),
    ]

    // The address as it is asked, or nil for one a key can't safely go to: it has to be https, or this Mac
    public static func address(_ typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        for end in ["/", "/chat/completions", "/"] where text.hasSuffix(end) { text.removeLast(end.count) }
        guard let parts = URLComponents(string: text), let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              text.wholeMatch(of: /[A-Za-z0-9:\/._~%\[\]-]+/) != nil else { return nil }
        return parts.scheme == "https" || (parts.scheme == "http" && isHere(host)) ? text : nil
    }

    private static func isHere(_ host: String) -> Bool { ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host) }
    public var thinks: Bool { id != Self.own }  // whether it can be told how long to think; other addresses may refuse to be
    public var isHere: Bool { URLComponents(string: address)?.host.map(Self.isHere) ?? false }
    public var host: String { URLComponents(string: address).flatMap { parts in parts.host.map { $0 + (parts.port.map { ":\($0)" } ?? "") } } ?? address }

    // MARK: - what is sent

    // thinking: nil leaves it to the model. The answer comes as a stream, see AskStream
    public func request(system: String, _ messages: [Message], key: String?, thinking: Thinking? = nil) throws -> URLRequest {
        let said = messages.map { ["role": $0.role.rawValue, "content": $0.text] }
        let effort = thinking?.rawValue
        func with(_ body: [String: Any], _ name: String, _ value: Any?) -> [String: Any] { value.map { body.merging([name: $0]) { $1 } } ?? body }
        switch style {
        case .responses:  // store: false, or they keep it for 30 days
            return try post("responses", with(["model": model, "instructions": system, "input": said, "store": false, "stream": true], "reasoning", effort.map { ["effort": $0] }), key)
        case .messages:  // the reference is the same each time, so it is asked to be kept for the next minutes
            return try post("messages", with(["model": model, "max_tokens": 64000, "messages": said, "stream": true,
                                              "system": [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]] as [String: Any]]],
                                             "output_config", effort.map { ["effort": $0] }), key)
        case .chat:
            return try post("chat/completions", with(["model": model, "messages": [["role": "system", "content": system]] + said, "stream": true,
                                                      "stream_options": ["include_usage": true]], "reasoning_effort", effort), key)
        }
    }

    public func modelsRequest(key: String?) -> URLRequest { request("models" + (style == .messages ? "?limit=100" : ""), key) }

    private func request(_ path: String, _ key: String?) -> URLRequest {
        var request = URLRequest(url: URL(string: "\(address)/\(path)")!, timeoutInterval: 60)
        request.setValue("letCAD Studio", forHTTPHeaderField: "User-Agent")  // the system's own names the project
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        if style == .messages {
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            request.setValue(key, forHTTPHeaderField: "x-api-key")
        } else if let key {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func post(_ path: String, _ body: [String: Any], _ key: String?) throws -> URLRequest {
        var request = request(path, key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
        return request
    }

    // MARK: - what comes back

    // a whole answer: from a stream, or from a service that doesn't stream
    public func reply(_ status: Int, _ data: Data, key: String?) throws -> Reply { try reply(object(status, data, key)) }

    func reply(_ body: [String: Any]) throws -> Reply {
        let usage = body["usage"] as? [String: Any]
        func count(_ names: String...) -> Int { names.lazy.compactMap { usage?[$0] as? Int }.first ?? 0 }
        func texts(_ content: Any?, _ type: String) -> [String] { ((content as? [[String: Any]]) ?? []).filter { $0["type"] as? String == type }.compactMap { $0["text"] as? String } }
        var text: String, cut = false, refused = false
        switch style {
        case .responses:
            let messages = (body["output"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "message" }
            text = messages.flatMap { texts($0["content"], "output_text") }.joined()
            cut = body["status"] as? String == "incomplete"
            refused = messages.contains { ($0["content"] as? [[String: Any]] ?? []).contains { $0["type"] as? String == "refusal" } }
        case .messages:
            text = texts(body["content"], "text").joined()
            cut = body["stop_reason"] as? String == "max_tokens"
            refused = body["stop_reason"] as? String == "refusal"
        case .chat:
            let choice = (body["choices"] as? [[String: Any]])?.first, message = choice?["message"] as? [String: Any]
            text = message?["content"] as? String ?? ""
            cut = choice?["finish_reason"] as? String == "length"
            refused = (message?["refusal"] as? String)?.isEmpty == false
        }
        if cut { throw AskProblem("\(name)'s answer was cut off: it got too long. Ask for less at a time") }
        if refused { throw AskProblem("\(name) refused to answer this") }
        if text.allSatisfy(\.isWhitespace) { throw AskProblem("\(name) sent an empty answer") }
        text = text.replacingOccurrences(of: "\r\n", with: "\n")
        return Reply(text: text, tokensIn: count("input_tokens", "prompt_tokens"), tokensOut: count("output_tokens", "completion_tokens"))
    }

    public func models(_ status: Int, _ data: Data, key: String?) throws -> [String] {
        // Gemini writes models/ in front of each, which it doesn't need
        (try object(status, data, key)["data"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }.map { $0.hasPrefix("models/") ? String($0.dropFirst(7)) : $0 }.sorted()
    }

    // whether it refused only because this model can't be told how long to think
    public func refusedThinking(_ status: Int, _ data: Data) -> Bool {
        status == 400 && String(decoding: data, as: UTF8.self).range(of: "effort|reasoning|thinking", options: [.regularExpression, .caseInsensitive]) != nil
    }

    func object(_ status: Int, _ data: Data, _ key: String?) throws -> [String: Any] {
        let json = try? JSONSerialization.jsonObject(with: data)
        let body = json as? [String: Any] ?? (json as? [[String: Any]])?.first  // Gemini puts an error in a list
        let error = body?["error"]
        if status == 200, error == nil || error is NSNull {
            guard let body else { throw AskProblem("\(name) sent something else than an answer") }
            return body
        }
        var said = (error as? [String: Any])?["message"] as? String ?? error as? String ?? ""
        if let key, !key.isEmpty { said = said.replacingOccurrences(of: key, with: "…") }  // some repeat it
        said = String(said.prefix(300))
        switch status {
        case 401, 403: throw AskProblem("\(name) didn't accept the key" + (said.isEmpty ? "" : ": \(said)"))
        case 404 where said.isEmpty: throw AskProblem("\(name) doesn't know the model \(model), or the address is wrong")
        case 429: throw AskProblem("\(name) says there were too many requests, or no credit is left" + (said.isEmpty ? "" : ": \(said)"))
        default: throw AskProblem("\(name) answered with an error (\(status))" + (said.isEmpty ? "" : ": \(said)"))
        }
    }
}

public struct AskProblem: Error, CustomStringConvertible, Equatable {
    public let description: String
    public init(_ text: String) { description = text }
}
