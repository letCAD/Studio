import Foundation

// An answer as it is written: server-sent events, put together into what the same service sends without streaming
struct AskStream {
    let provider: AskProvider
    let key: String?
    private(set) var text = ""
    private(set) var thought = ""  // what it tells of its thinking, if anything
    private var body: [String: Any]?  // the whole answer, once it ended
    private var usage: [String: Any] = [:]
    private var reason: String?  // why it ended

    init(_ provider: AskProvider, key: String?) { (self.provider, self.key) = (provider, key) }

    // one line of the stream
    mutating func take(_ line: String) throws {
        guard line.hasPrefix("data:"), let event = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any] else { return }
        let type = event["type"] as? String ?? ""
        if let error = event["error"], !(error is NSNull) { try fail(["error": error]) }
        func merge(_ found: Any?) { if let found = found as? [String: Any] { usage.merge(found) { $1 } } }
        switch provider.style {
        case .responses:
            switch type {
            case "response.output_text.delta": text += event["delta"] as? String ?? ""
            case "response.reasoning_summary_text.delta", "response.reasoning_text.delta": thought += event["delta"] as? String ?? ""
            case "response.completed", "response.incomplete": body = event["response"] as? [String: Any]
            case "response.failed": try fail(event["response"] as? [String: Any] ?? [:])
            case "error": try fail(["error": event])
            default: break
            }
        case .messages:
            let delta = event["delta"] as? [String: Any]
            switch type {
            case "message_start": merge((event["message"] as? [String: Any])?["usage"])
            case "content_block_delta":
                text += delta?["text"] as? String ?? ""
                thought += delta?["thinking"] as? String ?? ""
            case "message_delta":
                reason = delta?["stop_reason"] as? String ?? reason
                merge(event["usage"])
            case "message_stop": body = ["content": [["type": "text", "text": text]], "stop_reason": reason ?? "", "usage": usage]
            default: break
            }
        case .chat:
            merge(event["usage"])
            guard let choice = (event["choices"] as? [[String: Any]])?.first else { return }
            let delta = choice["delta"] as? [String: Any]
            text += delta?["content"] as? String ?? ""
            thought += delta?["reasoning_content"] as? String ?? delta?["reasoning"] as? String ?? ""
            reason = choice["finish_reason"] as? String ?? reason
        }
    }

    // once nothing more comes
    func reply() throws -> AskProvider.Reply {
        if let body { return try provider.reply(body) }
        guard provider.style == .chat, let reason else { throw AskProblem("The connection to \(provider.name) broke off before the answer was whole. Ask again") }
        return try provider.reply(["choices": [["finish_reason": reason, "message": ["content": text]]], "usage": usage])
    }

    private func fail(_ body: [String: Any]) throws { _ = try provider.object(200, JSONSerialization.data(withJSONObject: body), key) }
}
