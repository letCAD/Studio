import Code2CADCore
import Foundation

// A click on the model. The program builds the clicked part up to the edge step asked about, and answers with the rule
// that takes the edges clicked. One at a time: a new click stops the one before. All of it is used on the server's queue
final class EdgePicker: @unchecked Sendable {
    struct Asked: Decodable {
        struct Pick: Codable {
            let file: String?  // the edge step's file and line, or nil for the part as it's made
            let line: Int?
            let part: String
            let points: [[Double]]
            let reach: Double
            let makes: Bool?  // which line made the face clicked, instead of an edge rule
        }
        let values: [String: Double]  // the sizes shown
        let pick: Pick
    }
    typealias Done = @Sendable (Result<Data, Refusal>) -> Void

    private let queue: DispatchQueue, builder: Builder
    private var current: (turn: Int, process: Process, done: Done, output: Data)?
    private var turns = 0

    init(_ queue: DispatchQueue, _ builder: Builder) { (self.queue, self.builder) = (queue, builder) }

    var running: [Process] { [current?.process].compactMap { $0 } }

    // done: the program's answer as JSON
    func pick(_ asked: Asked, _ done: @escaping Done) throws {
        stop(.init(.notNow, "stopped"))
        let latest = builder.code.latest, compiled = builder.programs.compiled
        // only the model's own program picks, and it may still be of the code before a constant changed
        guard builder.stage != .code, builder.codeError == nil, latest.differsOnlyInSizes(from: compiled) else { throw Refusal(.notNow, "compiling") }
        let sizes = SizeRequest(values: asked.values, defaults: latest.changes(from: compiled), only: [asked.pick.part])
        let newline = Data([0x0a]), encoder = JSONEncoder()
        guard let first = try? encoder.encode(sizes), let second = try? encoder.encode(asked.pick) else { throw Refusal(.badRequest, "bad request") }
        do { try start(asking: first + newline + second + newline, done) } catch { stop(Self.noAnswer) }
    }

    private static let noAnswer = Refusal(.broken, "the program stopped without an answer")

    private func start(asking lines: Data, _ done: @escaping Done) throws {
        signal(SIGPIPE, SIG_IGN)
        turns += 1
        let turn = turns, process = Process(), input = Pipe(), output = Pipe()
        builder.programs.setProgram(of: process, ["pick"])
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        process.terminationHandler = { [self] _ in
            // its last line can still be on its way
            queue.asyncAfter(deadline: .now() + 0.5) { if self.current?.turn == turn { self.stop(Self.noAnswer) } }
        }
        current = (turn, process, done, Data())
        try process.run()
        reading(output) { [self] data in queue.async { self.read(data, turn) } }
        try input.fileHandleForWriting.write(contentsOf: lines)
        try input.fileHandleForWriting.close()
    }

    private func read(_ data: Data, _ turn: Int) {
        guard current?.turn == turn, !data.isEmpty else { return }
        current?.output.append(data)
        guard let (_, _, done, output) = current, let start = output.range(of: Data("PICK\t".utf8)),
            let end = output[start.upperBound...].firstIndex(of: 0x0a)
        else { return }
        current = nil
        done(.success(Data(output[start.upperBound..<end])))
    }

    private func stop(_ why: Refusal) {
        guard let old = current else { return }
        current = nil
        if old.process.isRunning { old.process.terminate() }
        old.done(.failure(why))
    }
}
