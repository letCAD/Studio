import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import Code2CADCore

@Suite struct AskTests {
    private func provider(_ id: String) -> AskProvider { AskProvider.all.first { $0.id == id }! }
    private func body(_ request: URLRequest) throws -> [String: Any] {
        let data = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func theBoxOfANewProjectMakesPlace() {
        let box = NewProject.starter("Hook")
        #expect(AskInstructions.request("a hook", files: ["Hook.swift": box], named: nil).contains("put the new part in its place"))
        #expect(!AskInstructions.request("a hook", files: ["Hook.swift": box.replacing("60.0", with: "70.0")], named: nil).contains("in its place"))
        #expect(!AskInstructions.request("a hook", files: ["Hook.swift": box, "Lid.swift": box], named: nil).contains("in its place"))
    }

    // MARK: - the providers

    @Test func asksInEachOnesWay() throws {
        let said = [AskProvider.Message(.user, "a cube")]
        let xai = try provider("xai").request(system: "rules", said, key: "secret")
        #expect(xai.url?.path == "/v1/responses" && xai.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(try body(xai)["store"] as? Bool == false && body(xai)["instructions"] as? String == "rules")
        #expect(xai.value(forHTTPHeaderField: "User-Agent") == "letCAD Studio")
        let claude = try provider("anthropic").request(system: "rules", said, key: "secret")
        #expect(claude.url?.path == "/v1/messages" && claude.value(forHTTPHeaderField: "x-api-key") == "secret" && claude.value(forHTTPHeaderField: "Authorization") == nil)
        let gemini = try provider("google").request(system: "rules", said, key: "secret")
        #expect(gemini.url?.path == "/v1beta/openai/chat/completions")
        #expect((try body(gemini)["messages"] as? [[String: String]])?.map { $0["role"] } == ["system", "user"])
    }

    @Test func readsEachOnesAnswer() throws {
        let responses = Data(#"{"status":"completed","output":[{"type":"reasoning"},{"type":"message","content":[{"type":"output_text","text":"Hi"}]}],"usage":{"input_tokens":5,"output_tokens":2}}"#.utf8)
        #expect(try provider("xai").reply(200, responses, key: nil) == .init(text: "Hi", tokensIn: 5, tokensOut: 2))
        let messages = Data(#"{"stop_reason":"end_turn","content":[{"type":"thinking","thinking":"…"},{"type":"text","text":"Hi"}]}"#.utf8)
        #expect(try provider("anthropic").reply(200, messages, key: nil).text == "Hi")
        let chat = Data(#"{"choices":[{"finish_reason":"stop","message":{"content":"Hi"}}],"usage":{"prompt_tokens":5,"completion_tokens":2}}"#.utf8)
        #expect(try provider("google").reply(200, chat, key: nil) == .init(text: "Hi", tokensIn: 5, tokensOut: 2))
        #expect(throws: AskProblem.self) { try provider("google").reply(200, Data(#"{"choices":[{"finish_reason":"length","message":{"content":"Hi"}}]}"#.utf8), key: nil) }
    }

    @Test func saysHowLongToThink() throws {
        let said = [AskProvider.Message(.user, "a cube")]
        #expect(try body(provider("xai").request(system: "", said, key: nil, thinking: .low))["reasoning"] as? [String: String] == ["effort": "low"])
        #expect(try body(provider("anthropic").request(system: "", said, key: nil, thinking: .low))["output_config"] as? [String: String] == ["effort": "low"])
        #expect(try body(provider("google").request(system: "", said, key: nil, thinking: .high))["reasoning_effort"] as? String == "high")
        #expect(try body(provider("xai").request(system: "", said, key: nil))["reasoning"] == nil)
        #expect(try provider("xai").refusedThinking(400, Data(#"{"error":"This model does not support parameter reasoningEffort."}"#.utf8)))
        #expect(!provider("xai").refusedThinking(400, Data(#"{"error":"Incorrect API key provided"}"#.utf8)))
    }

    @Test func putsAStreamTogether() throws {
        func read(_ id: String, _ lines: String...) throws -> AskProvider.Reply {
            var stream = AskStream(provider(id), key: "secret")
            for line in lines { try stream.take(line) }
            return try stream.reply()
        }
        #expect(try read("xai", "event: response.output_text.delta", #"data: {"type":"response.reasoning_summary_text.delta","delta":"Hm"}"#, #"data: {"type":"response.output_text.delta","delta":"H"}"#,
                         #"data: {"type":"response.completed","response":{"status":"completed","error":null,"output":[{"type":"message","content":[{"type":"output_text","text":"Hi"}]}],"usage":{"input_tokens":5,"output_tokens":2}}}"#) == .init(text: "Hi", tokensIn: 5, tokensOut: 2))
        #expect(try read("anthropic", #"data: {"type":"message_start","message":{"usage":{"input_tokens":5,"output_tokens":1}}}"#, #"data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"Hm"}}"#,
                         #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"H"}}"#, #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"i"}}"#,
                         #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":2}}"#, #"data: {"type":"message_stop"}"#) == .init(text: "Hi", tokensIn: 5, tokensOut: 2))
        #expect(try read("google", #"data: {"choices":[{"delta":{"content":"H"}}]}"#, #"data: {"choices":[{"delta":{"content":"i"},"finish_reason":"stop"}]}"#, #"data: {"choices":[],"usage":{"prompt_tokens":5,"completion_tokens":2}}"#, "data: [DONE]") == .init(text: "Hi", tokensIn: 5, tokensOut: 2))
        for id in ["xai", "anthropic", "google"] { #expect(throws: AskProblem.self) { try read(id, #"data: {"type":"response.output_text.delta","delta":"H"}"#) } }  // broke off
        #expect { try read("anthropic", #"data: {"type":"error","error":{"message":"Overloaded secret"}}"#) } throws: { "\($0)".hasSuffix("Overloaded …") }
    }

    @Test func errorsDontRepeatTheKey() {
        for text in [#"{"error":{"message":"Incorrect API key provided: secret-1"}}"#, #"[{"error":{"message":"Incorrect API key provided: secret-1"}}]"#, #"{"error":"Incorrect API key provided: secret-1"}"#] {
            #expect { try provider("xai").reply(401, Data(text.utf8), key: "secret-1") } throws: { "\($0)" == "xAI didn't accept the key: Incorrect API key provided: …" }
        }
    }

    @Test func keysOnlyGoToSafeAddresses() {
        #expect(AskProvider.address(" https://example.com/v1/ ") == "https://example.com/v1")
        #expect(AskProvider.address("http://localhost:11434/v1/chat/completions") == "http://localhost:11434/v1")
        for bad in ["http://example.com/v1", "http://localhost.example.com/v1", "https://me:pass@example.com/v1", "https://example.com/v1?key=1", "file:///etc", "example.com", "https://a\" -w \"b"] { #expect(AskProvider.address(bad) == nil, "\(bad)") }
    }

    @Test func settingsKeepAModelForEach() {
        var settings = AskSettings()
        #expect(settings.chosen.id == "xai")
        settings.models["xai"] = "grok-next"
        #expect(settings.chosen.model == "grok-next")
        (settings.provider, settings.address) = ("other", "http://localhost:1234/v1")
        #expect(settings.chosen.host == "localhost:1234" && settings.chosen.isHere)
    }

    // MARK: - its answer

    @Test func findsTheFiles() {
        let reply = "A lid.\n\n```swift Lid.swift\nimport LetCAD\n```\n\nCase.swift:\n```swift\nlet a = 1\n```\n```swift\nstruct Knob: Solid {}\n```\nDELETE Old.swift\nDELETE Never.swift\n"
        let answer = AskAnswer(reply, known: ["case.swift", "Old.swift"])
        #expect(answer.text == "A lid." && answer.deleted == ["Old.swift"] && answer.problems.isEmpty)
        #expect(answer.files == ["Lid.swift": "import LetCAD\n", "case.swift": "let a = 1\n", "Knob.swift": "struct Knob: Solid {}\n"])
        #expect(AskAnswer("How wide?", known: []).isEmpty)
    }

    @Test func staysInTheModelsFolder() {
        #expect(AskAnswer("```swift ../../Package.swift\nx\n```", known: ["Cube.swift"]).files.keys.allSatisfy { !$0.contains("/") })
        #expect(AskAnswer("```swift main.swift\nx\n```", known: []).files.isEmpty)
        #expect(!AskAnswer("```\nx\n```", known: []).problems.isEmpty)
    }

    @Test func refusesWhatIsntAShape() {
        func refused(_ text: String, before: [String: String] = [:], parts: Bool = false) -> Bool { !AskAnswer.refusals(["A.swift": text], before: before, parts: parts).isEmpty }
        #expect(!refused("import LetCAD\nimport Foundation\n// connect the walls, open at the top\nlet a = sin(1)\nBox(3).hollow(wall: 1, open: .top)"))
        for bad in ["import Darwin", "import LetCAD; import AppKit", "@testable import Network", "import func Darwin.system", "FileManager.default", "`Process`()", "Text(\"\\(ProcessInfo.processInfo)\")", "system(\"ls\")", "try? \"x\".write(toFile: \"/tmp/x\", atomically: true)"] { #expect(refused(bad), "\(bad)") }
        #expect(refused("import Parts") && !refused("import Parts", parts: true))
        #expect(!refused("FileManager.default", before: ["B.swift": "let f = FileManager.default"]))  // the person's own
    }

    @Test func checksWhatStudioNeeds() {
        let cube = "import LetCAD\nstruct Cube: Solid {\n    var side = 40  // 10...80\n    var body: some Solid { Box(side) }\n}\n"
        #expect(AskCheck.problems(["Cube.swift": cube], named: nil).isEmpty)
        #expect(AskCheck.problems(["Cube.swift": cube, "Lid.swift": cube.replacingOccurrences(of: "Cube", with: "Lid")], named: nil).count == 1)  // no assembly
        #expect(AskCheck.problems(["Cube.swift": cube.replacingOccurrences(of: "= 40", with: "= 400")], named: nil) == ["Cube.swift, line 3: side isn't in its range"])
    }

    @Test func tellsWhereAnErrorIs() {
        let log = "/tmp/x/Cube.swift:2:5: error: no member 'filet'\nBox(3).filet(2)\n    ^\n/tmp/x/Cube.swift:2:5: error: no member 'filet'\n"
        #expect(AskCheck.errors(log, ["Cube.swift": "import LetCAD\n    Box(3).filet(2)"]) == ["Cube.swift, line 2: no member 'filet' in `Box(3).filet(2)`"])
    }

    @Test func listsLetCADsNames() {
        let text = "public struct Box: Solid {\n    public typealias Body = Never\n    public init(_ size: Double) { self.size = size }\n    var hidden = 1\n}\nextension Solid {\n    /// Rounds.\n    public func fillet(_ radius: Double, edges selector: Edges = .all, file: String = #fileID, line: Int = #line) -> Modified {\n}\n"
        #expect(AskInstructions.signatures(text) == ["struct Box: Solid", "    init(_ size: Double)", "extension Solid", "    func fillet(_ radius: Double, edges selector: Edges = .all) -> Modified"])
    }

    @Test func goesOnFromAnAnswer() {
        var talk = Asking.Talk(files: ["A.swift": "a", "B.swift": "b"])
        (talk.messages, talk.changed, talk.deleted) = ([.init(.user, "x"), .init(.assistant, "y")], ["A.swift": "c"], ["B.swift"])
        #expect(talk.going(on: talk.files)?.changed == ["A.swift": "c"])  // not taken yet
        let taken = talk.going(on: ["A.swift": "c"])
        #expect(taken?.messages.count == 2 && taken?.changed.isEmpty == true && taken?.files == ["A.swift": "c"])
        #expect(talk.going(on: ["A.swift": "mine"]) == nil)
    }

    // MARK: - the key

    @Test func keychain() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ask-\(UUID().uuidString).keychain-db").path
        #if os(Linux)
        defer {
            // a file of its own, that nobody else can read
            #expect((try? FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? NSNumber)?.intValue == 0o600)
            try? FileManager.default.removeItem(atPath: file)
        }
        #else
        func security(_ arguments: String...) throws { let p = try Process.run(URL(fileURLWithPath: "/usr/bin/security"), arguments: arguments); p.waitUntilExit() }
        try security("create-keychain", "-p", "test", file)
        try security("unlock-keychain", "-p", "test", file)
        defer { try? security("delete-keychain", file) }
        #endif
        let (one, two) = ("https://example.com/v1", "https://example.org/v1")
        #expect(!AskKey.exists(for: one, keychain: file))
        try AskKey.save("xai-a\"b\\c$1", for: one, keychain: file)
        #expect(AskKey.read(for: one, keychain: file) == "xai-a\"b\\c$1" && AskKey.read(for: two, keychain: file) == nil)
        try AskKey.save("xai-new", for: one, keychain: file)
        #expect(AskKey.read(for: one, keychain: file) == "xai-new")
        AskKey.remove(for: one, keychain: file)
        #expect(!AskKey.exists(for: one, keychain: file))
        #expect(throws: AskProblem.self) { try AskKey.save("two\nlines", for: one, keychain: file) }
    }
}
