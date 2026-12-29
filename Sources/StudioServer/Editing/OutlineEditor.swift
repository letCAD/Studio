import Foundation
import StudioCore

// The code of the sketches drawn by rules: the names behind their sizes, and rules added to them. c2c reads it, see
// EditingCommand. All of it is used on the server's queue
struct OutlineEditor {
    let builder: Builder, writer: CodeWriter, command: EditingCommand

    struct Look: Decodable {
        let sides: [OutlineRequest.Side]
        let rules: [OutlineRequest.Place?]
    }

    func read(_ asked: Look, _ done: @escaping EditingCommand.Done<OutlineAnswer>) throws {
        try ask(OutlineRequest(module: builder.project.module, code: code(), sides: asked.sides, rules: asked.rules), done) { _ in }
    }

    struct Add: Decodable {
        let sides: [OutlineRequest.Side]  // those picked
        let names: [String]
        let rule: String
        let code: String  // of their file, as the page has it
    }

    func add(_ asked: Add, _ done: @escaping EditingCommand.Done<OutlineAnswer>) throws {
        let file = asked.sides.first?.at.file ?? "", changed = Refusal(.notNow, "Not added, the code changed in the meantime")
        guard builder.code.text(file) == asked.code else { throw changed }
        let add = OutlineRequest.Add(sides: Array(asked.sides.indices), names: asked.names, rule: asked.rule)
        try ask(OutlineRequest(module: builder.project.module, code: code(), sides: asked.sides, rules: [], add: add), done) { [builder, writer] answer in
            guard let added = answer.added else { return }
            guard builder.code.text(file) == asked.code, writer.write(.init(file: file, at: added.at, remove: added.remove, insert: added.insert))
            else { throw changed }
        }
    }

    private func ask(_ request: OutlineRequest, _ done: @escaping EditingCommand.Done<OutlineAnswer>, write: @escaping @Sendable (OutlineAnswer) throws -> Void)
        throws
    {
        try command.ask("outline", known: "CODE2CAD_OUTLINES", to: "change sketches", request, done) { (answer: OutlineAnswer) in
            if let problem = answer.problem { throw Refusal(.notNow, problem) }
            try write(answer)
        }
    }

    private func code() throws -> [RenameRequest.File] {
        let paths = builder.code.swiftFiles(), files = paths.compactMap(builder.code.sameBytes)
        guard files.count == paths.count else { throw Refusal(.notNow, "A Swift file can't be read") }
        return files.map(RenameRequest.File.init)
    }
}
