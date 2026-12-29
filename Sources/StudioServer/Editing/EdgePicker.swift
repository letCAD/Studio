import StudioCore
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
        let at: StepBuilder.Place?  // the part is shown as it was after this step
    }
    typealias Done = @Sendable (Result<Data, Refusal>) -> Void

    private let queue: DispatchQueue, builder: Builder, stepper: StepBuilder
    private var current: (turn: Int, process: Process, done: Done, output: Data)?
    private var turns = 0

    init(_ queue: DispatchQueue, _ builder: Builder, _ stepper: StepBuilder) { (self.queue, self.builder, self.stepper) = (queue, builder, stepper) }

    var running: [Process] { [current?.process].compactMap { $0 } }

    // done: the program's answer as JSON
    func pick(_ asked: Asked, _ done: @escaping Done) throws {
        stop(.init(.notNow, "stopped"))
        let process = Process(), newer: [String: Double]
        if let place = asked.at {
            newer = try stepper.setProgram(of: process, ["pick"], at: place)
        } else {
            let latest = builder.code.latest, compiled = builder.programs.compiled
            // only the model's own program picks, and it may still be of the code before a constant changed
            guard builder.stage != .code, builder.codeError == nil, latest.differsOnlyInSizes(from: compiled) else { throw Refusal(.notNow, "compiling") }
            builder.programs.setProgram(of: process, ["pick"])
            newer = latest.changes(from: compiled)
        }
        let sizes = SizeRequest(values: asked.values, defaults: newer, only: [asked.pick.part])
        let newline = Data([0x0a]), encoder = JSONEncoder()
        guard let first = try? encoder.encode(sizes), let second = try? encoder.encode(asked.pick) else { throw Refusal(.badRequest, "bad request") }
        do { try start(process, asking: first + newline + second + newline, done) } catch { stop(Self.noAnswer) }
    }

    private static let noAnswer = Refusal(.broken, "the program stopped without an answer")

    private func start(_ process: Process, asking lines: Data, _ done: @escaping Done) throws {
        signal(SIGPIPE, SIG_IGN)
        turns += 1
        let turn = turns, input = Pipe(), output = Pipe()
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
