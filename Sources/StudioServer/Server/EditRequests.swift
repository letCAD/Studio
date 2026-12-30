import StudioCore
import Foundation

// changes to the code, typed or made on the model
extension Requests {
    func numbers(_ request: Request) throws -> Answer { .done(writer.write(try request.json([NumberEdit].self))) }

    private struct Text: Decodable { let file, old, new: String }

    // a whole file typed in the viewer
    func text(_ request: Request) throws -> Answer {
        let asked = try request.json(Text.self)
        return .done(writer.write(asked.new, over: asked.old, in: asked.file))
    }

    func lines(_ request: Request) throws -> Answer { .done(writer.write(try request.json(CodeWriter.LinesEdit.self))) }

    private struct Edits: Decodable {
        let edits: [FileEdit]
        let parts: [String: String]
        let back: Bool
    }

    // undoes a change made on the model, or makes it again
    func edits(_ request: Request) throws -> Answer {
        let asked = try request.json(Edits.self)
        try writer.write(asked.back ? asked.edits.map(\.reversed) : asked.edits, parts: asked.parts)
        return .text("")
    }

    // MARK: - the shape of a part. Without what to do, some only say what the page needs to know of the code

    func pick(_ request: Request, _ reply: @escaping Reply) throws {
        try picker.pick(try request.json()) { reply($0.answer) }
    }

    func bevel(_ request: Request) throws -> Answer { .json(try shapes.edges(try request.json())) }

    func hole(_ request: Request) throws -> Answer {
        let asked = try request.json(ShapeEditor.HoleRequest.self)
        guard let hole = asked.hole else { return .json(try shapes.lookAtHoles(asked.owner, after: asked.after)) }
        return .json(try shapes.hole(hole, in: asked.owner, after: asked.after))
    }

    func keepSteps(_ request: Request) throws -> Answer { .json(try shapes.keepSteps(try request.json())) }

    func removeStep(_ request: Request) throws -> Answer { .json(try shapes.removeStep(try request.json())) }

    func moveStep(_ request: Request) throws -> Answer { .json(try shapes.moveStep(try request.json())) }

    func draw(_ request: Request) throws -> Answer { .json(try shapes.sketch(try request.json())) }

    func pull(_ request: Request) throws -> Answer {
        let asked = try request.json(ShapeEditor.PushPullRequest.self)
        guard let face = asked.face else { return .json(try shapes.lookAtFace(asked)) }
        return .json(try shapes.pushPull(face, of: asked.owner))
    }

    func name(_ request: Request) throws -> Answer {
        let asked = try request.json(ShapeEditor.VariableRequest.self)
        guard let name = asked.name else { return .json(try shapes.lookAtNumber(asked)) }
        return .json(try shapes.variable(asked, called: name))
    }

    func material(_ request: Request) throws -> Answer { .json(try shapes.material(try request.json())) }

    // MARK: - whole parts

    func add(_ request: Request, _ reply: @escaping Reply) throws { try parts.add(try request.json()) { reply($0.answer) } }
    func copy(_ request: Request, _ reply: @escaping Reply) throws { try parts.copy(try request.json()) { reply($0.answer) } }
    func move(_ request: Request, _ reply: @escaping Reply) throws { try parts.move(try request.json()) { reply($0.answer) } }
    func rename(_ request: Request, _ reply: @escaping Reply) throws { try parts.rename(try request.json()) { reply($0.answer) } }
    func delete(_ request: Request, _ reply: @escaping Reply) throws { try parts.delete(try request.json("part")) { reply($0.answer) } }
    func reference(_ request: Request, _ reply: @escaping Reply) throws { try parts.reference(try request.json("part")) { reply($0.answer) } }

    // MARK: - sketches drawn by rules

    func outline(_ request: Request, _ reply: @escaping Reply) throws { try outlines.read(try request.json()) { reply($0.answer) } }
    func outlineRule(_ request: Request, _ reply: @escaping Reply) throws { try outlines.add(try request.json()) { reply($0.answer) } }
}
