import Code2CADCore
import Foundation

// The instant preview. A program runs once and stays, describing the model for each set of sizes it is given, without
// OpenCascade making anything: the viewer draws that on the GPU while the draft is built. All of it is used on the server's queue
final class Previewer: @unchecked Sendable {
    // what it is asked to describe
    struct Asked: Decodable {
        let values: [String: Double]  // the sizes shown
        let drafts: [String: String]?  // the files typed in and not saved
    }
    typealias Done = @Sendable (Result<Data, Refusal>) -> Void

    // the program, and those waiting for its answers
    private struct Running {
        let turn: Int  // which one, so a late answer from one that was stopped is dropped
        let process: Process
        let input: FileHandle
        var waiting: [(done: Done, asked: Date, code: String)] = []  // answered in order
        var output = Data()  // what has come back after the last whole line
    }

    // What an answer shows of the code: "built", what the model on screen was made of; "saved", newer than that;
    // "typed", with numbers that aren't saved yet; "older", without the changes since, which need a compile
    private struct Plan {
        var live = false
        var request: SizeRequest
        var code: String
    }

    private let queue: DispatchQueue, builder: Builder
    private var running: [Bool: Running] = [:]  // true: the live program
    private var turns = 0

    init(_ queue: DispatchQueue, _ builder: Builder) { (self.queue, self.builder) = (queue, builder) }

    // done: the answer of the program as JSON, with the shader of each part
    func describe(_ asked: Asked, _ done: @escaping Done) {
        let plan = plan(asked.values, asked.drafts ?? [:]), live = plan.live
        if let oldest = running[live]?.waiting.first, Date().timeIntervalSince(oldest.asked) > 3 { stop(live: live) }  // stuck in the model's code
        guard (running[live]?.waiting.count ?? 0) < 4 else { return done(.failure(.init(.busy, "busy"))) }
        if running[live] == nil { start(live: live) }
        guard running[live] != nil else { return done(.failure(.init(.unavailable, "no preview"))) }
        guard var line = try? JSONEncoder().encode(plan.request) else { return done(.failure(.init(.badRequest, "bad request"))) }
        line.append(0x0a)
        running[live]?.waiting.append((done, Date(), plan.code))
        do { try running[live]?.input.write(contentsOf: line) } catch { stop(live: live) }
    }

    private func plan(_ values: [String: Double], _ drafts: [String: String]) -> Plan {
        let saved = builder.code.texts()
        let typed = saved.merging(drafts.filter { saved[$0.key] != nil }) { $1 }
        let asSaved = builder.shownCurrent ? "built" : "saved"
        let isTyped = !drafts.isEmpty && LiveCode(saved).changes(to: LiveCode(typed))?.isEmpty != true
        return plan(values, typed, isTyped ? "typed" : asSaved)
            ?? plan(values, saved, isTyped ? "older" : asSaved)
            ?? Plan(request: request(values, builder.code.latest), code: "older")
    }

    // the program the model is built with, when the code differs from its own only in sizes; else the live one, if it can be told
    private func plan(_ values: [String: Double], _ texts: [String: String], _ code: String) -> Plan? {
        let sizes = SizeCode(texts), latest = builder.code.latest, programs = builder.programs
        // a size typed was changed last, so it wins over its slider
        let values = values.filter { key, _ in sizes.defaults[key] == latest.defaults[key] }
        if sizes.differsOnlyInSizes(from: programs.compiled) { return Plan(request: request(values, sizes), code: code) }
        guard let numbers = programs.live?.code.changes(to: LiveCode(texts)) else { return nil }
        return Plan(
            live: true, request: SizeRequest(values: values, defaults: [:], only: builder.focus?.sorted(), numbers: Programs.byPlace(numbers)), code: code)
    }

    private func request(_ values: [String: Double], _ sizes: SizeCode) -> SizeRequest {
        SizeRequest(values: values, defaults: sizes.changes(from: builder.programs.compiled), only: builder.focus?.sorted())
    }

    // MARK: - its program

    func start(live: Bool) {
        signal(SIGPIPE, SIG_IGN)  // a write to one that quit fails instead of stopping the server
        turns += 1
        let turn = turns, process = Process(), input = Pipe(), output = Pipe()
        builder.programs.setProgram(of: process, live: live, ["sketch"])
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        process.terminationHandler = { [self] _ in
            queue.async { if self.running[live]?.turn == turn { self.stop(live: live) } }
        }
        guard (try? process.run()) != nil else { return running[live] = nil }
        reading(output) { [self] data in queue.async { self.read(data, live, turn) } }
        running[live] = Running(turn: turn, process: process, input: input.fileHandleForWriting)
    }

    func stop(live: Bool) {
        guard let old = running.removeValue(forKey: live) else { return }
        try? old.input.close()
        if old.process.isRunning { old.process.terminate() }
        for waiting in old.waiting { waiting.done(.failure(.init(.unavailable, "no preview"))) }
    }

    private func read(_ data: Data, _ live: Bool, _ turn: Int) {
        guard running[live]?.turn == turn, !data.isEmpty else { return }
        running[live]?.output.append(data)
        while let output = running[live]?.output, let end = output.firstIndex(of: 0x0a) {
            let line = output[output.startIndex..<end]
            running[live]?.output = Data(output[(end + 1)...])
            let mark = Data("SKETCH\t".utf8)
            guard line.starts(with: mark), let first = running[live]?.waiting.first else { continue }  // something the model printed
            running[live]?.waiting.removeFirst()
            first.done(.success(Self.withShaders(Data(line.dropFirst(mark.count)), code: first.code)))
        }
    }

    // each part with the GLSL that Code2CADCore's PreviewShader makes of it, for the page; the Mac app makes Metal of the same tree
    private static func withShaders(_ json: Data, code: String) -> Data {
        guard var object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return json }
        object["code"] = code
        if var parts = object["parts"] as? [[String: Any]], let decoded = (try? JSONDecoder().decode(PreviewTree.self, from: json))?.parts,
            decoded.count == parts.count
        {
            for i in parts.indices where decoded[i].opaque != true {
                let compiled = PreviewShader.compile(decoded[i].node, for: .glsl)
                parts[i]["shader"] = ["source": compiled.source, "numbers": compiled.numbers.map(Double.init)] as [String: Any]
            }
            object["parts"] = parts
        }
        return (try? JSONSerialization.data(withJSONObject: object)) ?? json
    }
}

// a line to a program that previews or picks: the sizes, and defaults newer than its program
struct SizeRequest: Encodable {
    let values, defaults: [String: Double]
    let only: [String]?  // the focused parts, so a focused model is described alone, as it's built alone
    var numbers: [String: String]? = nil  // told to the live program, by their place in the code
}
