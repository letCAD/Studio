import Code2CADCore
import Foundation

// Changes to whole parts: adding, copying, moving, renaming and deleting them. c2c works them out, as only that has the
// Swift parser, see Code2CADEditing, and answers with the edits, which are kept for undo. Asked without what to do, it
// only says whether it can. All of it is used on the server's queue
final class PartEditor: @unchecked Sendable {
    typealias Done<Answer> = @Sendable (Result<Answer, any Error>) -> Void

    private let queue: DispatchQueue, builder: Builder, writer: CodeWriter
    private let libraryNames: () -> Set<String>  // letCAD's, which a part can't have
    private var movedCode: SizeCode?  // the code after a part was moved, until something else in it changes: the next move doesn't wait for the build

    init(_ queue: DispatchQueue, _ builder: Builder, _ writer: CodeWriter, libraryNames: @escaping () -> Set<String>) {
        (self.queue, self.builder, self.writer, self.libraryNames) = (queue, builder, writer, libraryNames)
    }

    // MARK: - what can be done

    struct Rename: Decodable {
        let part: String
        let to: String?
    }

    // gives a part another name wherever it is known by it
    func rename(_ asked: Rename, _ done: @escaping Done<RenameAnswer>) throws {
        let model = try model()
        let request = RenameRequest(
            part: asked.part, to: asked.to, module: model.module, parts: model.parts, code: model.code, config: model.config, tests: model.tests,
            taken: libraryNames())
        try ask("rename", known: "CODE2CAD_RENAMES", request, done) { [writer] (answer: RenameAnswer) in
            try Self.check(answer.problem)
            if let rename = answer.rename { try writer.write(rename.edits, parts: rename.parts) }
        }
    }

    struct Add: Decodable {
        let shape: AddRequest.Shape?
        let name: String?
        let right: Double?
    }

    // a cube or a cylinder beside the model, in a file of its own
    func add(_ asked: Add, _ done: @escaping Done<AddAnswer>) throws {
        let model = try model()
        let request = AddRequest(
            shape: asked.shape, name: asked.name, right: asked.right ?? 0, module: model.module, parts: model.parts.map(\.name), code: model.code,
            config: model.config,
            taken: libraryNames())
        try ask("add", known: "CODE2CAD_ADDS", request, done) { [writer] (answer: AddAnswer) in
            try Self.check(answer.problem)
            if let added = answer.added { try writer.write(added.edits) }
        }
    }

    // takes a part out with its file and all that goes by its name, or says what still uses it
    func delete(_ part: String, _ done: @escaping Done<DeleteAnswer>) throws {
        try ask("delete", known: "CODE2CAD_DELETES", model().request(part), done) { [writer] (answer: DeleteAnswer) in
            guard answer.place == nil else { return }  // the page shows that place in the code, so it isn't only a text
            try Self.check(answer.problem)
            if let deleted = answer.deleted { try writer.write(deleted.edits) }
        }
    }

    // makes a part one that is only shown, or one that is made again: `.ghost()` on its lines in the assembly
    func reference(_ part: String, _ done: @escaping Done<ReferenceAnswer>) throws {
        try ask("reference", known: "CODE2CAD_REFERENCES", model().request(part), done) { [writer] (answer: ReferenceAnswer) in
            try Self.check(answer.problem)
            if let changed = answer.changed { try writer.write(changed.edits) }
        }
    }

    struct Move: Decodable {
        let part: String
        let by: [Double]?  // x, y and z in mm
    }

    // the numbers of the `.offset(…)` on its line in the assembly
    func move(_ asked: Move, _ done: @escaping Done<MoveAnswer>) throws {
        // moving a part changes nothing else, so the parts shown before are those of the code after it
        let request = MoveRequest(try model(afterMove: true).request(asked.part), by: asked.by)
        try ask("move", known: "CODE2CAD_MOVES", request, done) { [self] (answer: MoveAnswer) in
            try Self.check(answer.problem)
            guard let moved = answer.moved else { return }
            try writer.write(moved.edits)
            movedCode = builder.code.latest
        }
    }

    struct Copy: Decodable {
        let part: String
        let way: CopyRequest.Way
    }

    // another one of a part, beside it or mirrored, or a pattern of it
    func copy(_ asked: Copy, _ done: @escaping Done<CopyAnswer>) throws {
        let code = builder.code, package = code.sameBytes("Package.swift").map(RenameRequest.File.init)
        let request = CopyRequest(asked.way, model: try model().request(asked.part), package: package, hasParts: code.hasParts, taken: libraryNames())
        try ask("copy", known: "CODE2CAD_COPIES", request, done) { [writer] (answer: CopyAnswer) in
            try Self.check(answer.problem)
            if let made = answer.made { try writer.write(made.edits) }
        }
    }

    private static func check(_ problem: String?) throws {
        if let problem { throw Refusal(.notNow, problem) }
    }

    // MARK: - asking c2c

    // the parts shown, and what the model's files say now
    private struct Model {
        let module: String
        let parts: [RenameRequest.Part]
        let printed: [String]  // the names of those that aren't only shown
        let code: [RenameRequest.File]
        let config, tests: RenameRequest.File?

        func request(_ part: String) -> DeleteRequest {
            DeleteRequest(part: part, module: module, parts: parts, printed: printed, code: code, config: config, tests: tests)
        }
    }

    private func model(afterMove: Bool = false) throws -> Model {
        let code = builder.code, isMoved = afterMove && movedCode == code.latest && builder.codeError == nil
        guard isMoved, let shown = builder.report else { return try model(of: builder.currentReport()) }
        return try model(of: shown)
    }

    private func model(of report: Report) throws -> Model {
        let code = builder.code, paths = code.swiftFiles(), files = paths.compactMap(code.sameBytes)
        guard files.count == paths.count else { throw Refusal(.notNow, "A Swift file can't be read") }
        return Model(
            module: builder.project.module, parts: report.all.map { .init(name: $0.name, owner: $0.owner) }, printed: report.parts.map(\.name),
            code: files.map(RenameRequest.File.init), config: code.sameBytes(code.config).map(RenameRequest.File.init),
            tests: code.sameBytes(code.tests).map(RenameRequest.File.init))
    }

    // write: makes the changes of the answer, or throws what is wrong
    private func ask<Answer: Codable & Sendable>(
        _ word: String, known: String, _ request: some Encodable, _ done: @escaping Done<Answer>, write: @escaping @Sendable (Answer) throws -> Void
    ) throws {
        let command = try command(word, known: known)
        guard let asked = try? JSONEncoder().encode(request) else { throw Refusal(.notNow, "That can't be worked out") }
        DispatchQueue.global(qos: .userInitiated).async { [queue] in
            let answer = Self.run(command, word, asked).flatMap { try? JSONDecoder().decode(Answer.self, from: $0) }
            queue.async {
                done(
                    Result {
                        guard let answer else { throw Refusal(.notNow, "That couldn't be worked out") }
                        try write(answer)
                        return answer
                    })
            }
        }
    }

    private func command(_ word: String, known: String) throws -> String {
        let environment = ProcessInfo.processInfo.environment
        guard let command = environment["CODE2CAD_COMMAND"] else { throw Refusal(.notNow, "Start the viewer with letcad to \(word) parts") }
        guard environment[known] != nil else {
            throw Refusal(.notNow, "The letcad command is older than Studio. Run make install in \(builder.programs.code2cad.path), then start Studio again")
        }
        return command
    }

    private static func run(_ command: String, _ word: String, _ asked: Data) -> Data? {
        signal(SIGPIPE, SIG_IGN)
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = [word]
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        guard (try? process.run()) != nil else { return nil }
        try? input.fileHandleForWriting.write(contentsOf: asked)  // it reads all of it before it answers
        try? input.fileHandleForWriting.close()
        let answer = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return answer
    }
}
