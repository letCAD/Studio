import StudioCore
import Foundation
import struct LetCAD.Material

// Changes the shape of a part from the model: each adds a line to the code of the struct that makes it, or changes one
struct ShapeEditor {
    let builder: Builder, writer: CodeWriter
    private var code: ModelCode { builder.code }

    // what was written, for undo, and where
    struct Written: Encodable {
        let edits: [FileEdit]
        let file, find: String  // the file's name, and the line to show
    }

    private func write(_ made: (edits: [FileEdit], file: String, find: String)) throws -> Written {
        try writer.write(made.edits)
        return Written(edits: made.edits, file: (made.file as NSString).lastPathComponent, find: made.find)
    }

    private var files: [(path: String, text: String)] { code.swiftFiles().compactMap(code.sameBytes) }

    // MARK: - edges

    struct EdgeRequest: Decodable {
        let owner, step: String
        let size: Double
        let rule: String?  // none for all the edges, or no side left open
        let limit: Double?  // the size has to stay below it
        let variable: Bool?  // its size gets a name and a slider
        let after: StepEdit.Place?  // the part is shown as it was after that step, and the call goes there
    }

    // `.chamfer(1, edges: .top)`, for edges clicked on the model
    func edges(_ asked: EdgeRequest) throws -> Written {
        guard EdgeEdit.words.contains(asked.step) else {
            throw Refusal(.notNow, "Restart letcad: it is older than this page and doesn't know .\(asked.step) yet")
        }
        guard asked.size > 0, asked.size < 1000 else { throw Refusal(.notNow, "The size has to be above 0 and under 1000 mm, not \(asked.size)") }
        guard !(asked.rule ?? "").contains(where: \.isNewline) else { throw Refusal(.notNow, "The rule for these edges can't be written, choose others") }
        try builder.needCurrent()
        let made = try EdgeEdit.edits(
            asked.step, asked.size, rule: asked.rule, named: asked.variable == true, below: asked.limit, to: asked.owner, after: asked.after, in: files)
        return try write((made.edits, made.file, made.call))
    }

    // MARK: - holes

    struct HoleRequest: Decodable {
        let owner: String
        let hole: HoleEdit.Hole?
        let after: StepEdit.Place?  // as for the edges
    }

    // what the page needs to know of the code to place one
    func lookAtHoles(_ owner: String, after place: StepEdit.Place?) throws -> HoleEdit.Look {
        try builder.needCurrent()
        return try HoleEdit.look(owner, after: place, in: files)
    }

    // `.cut(on: .front) { Circle(d: 5) }`, for a place clicked on the model
    func hole(_ hole: HoleEdit.Hole, in owner: String, after place: StepEdit.Place?) throws -> Written {
        try builder.needCurrent()
        return try write(HoleEdit.edits(hole, to: owner, after: place, in: files, package: code.sameBytes("Package.swift"), hasParts: code.hasParts))
    }

    // MARK: - steps

    struct StepsRequest: Decodable {
        let owner: String
        let off: [Int]  // from 0
        let names: [String]  // of all its steps, as the page has them
    }

    // the steps that are off in the viewer become comments, and the others code again
    func keepSteps(_ asked: StepsRequest) throws -> Written {
        try builder.needCurrent()
        return try write(StepOff.edits(asked.off, of: asked.owner, names: asked.names, in: files))
    }

    struct RemoveRequest: Decodable {
        let owner: String
        let step: Int  // from 0
        let names: [String]
    }

    func removeStep(_ asked: RemoveRequest) throws -> Written {
        try builder.needCurrent()
        return try write(StepMove.remove(asked.step, of: asked.owner, names: asked.names, in: files))
    }

    func moveStep(_ asked: StepMove.Asked) throws -> Written {
        try builder.needCurrent()
        return try write(StepMove.move(asked, in: files))
    }

    // MARK: - sketches

    struct SketchRequest: Decodable {
        let owner: String
        let drawing: SketchEdit.Drawing
    }

    // drawn on a face and extruded
    func sketch(_ asked: SketchRequest) throws -> Written {
        try builder.needCurrent()
        return try write(SketchEdit.edits(asked.drawing, to: asked.owner, in: files))
    }

    // MARK: - push and pull

    struct PushPullRequest: Decodable {
        let owner: String
        let file: String?
        let line: Int?  // from 1
        let face: PushPullEdit.Face?
    }

    struct PushPullLook: Encodable {
        let numbers: [PushPullEdit.Number]
        var look: HoleEdit.Look?
        var problem: String?  // why the face can't go alone
    }

    // what in the code may move the face made on that line
    func lookAtFace(_ asked: PushPullRequest) throws -> PushPullLook {
        try builder.needCurrent()
        let texts = code.texts().sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
        var look = PushPullLook(numbers: PushPullEdit.numbers(file: asked.file, line: asked.line, owner: asked.owner, in: texts))
        do { look.look = try HoleEdit.look(asked.owner, in: files) } catch { look.problem = "\(error)" }
        return look
    }

    // a face pulled out or pushed in alone
    func pushPull(_ face: PushPullEdit.Face, of owner: String) throws -> Written {
        try builder.needCurrent()
        return try write(PushPullEdit.edits(face, to: owner, in: files))
    }

    // MARK: - numbers with a name

    struct VariableRequest: Decodable {
        let file: String
        let line, column: Int
        let name: String?
        let slider: Bool?
        let also: [VariableEdit.Place]?
    }

    private func place(_ asked: VariableRequest) -> VariableEdit.Place {
        VariableEdit.Place(file: code.folder + "/" + asked.file, line: asked.line, column: asked.column)
    }

    // what the number clicked in the code could be called, and where else it is
    func lookAtNumber(_ asked: VariableRequest) throws -> VariableEdit.Look { try VariableEdit.look(place(asked), in: files) }

    func variable(_ asked: VariableRequest, called name: String) throws -> Written {
        try write(VariableEdit.edits(place(asked), name: name, slider: asked.slider == true, also: asked.also ?? [], in: files))
    }

    // MARK: - materials

    struct MaterialRequest: Decodable {
        let part: String
        let preset: String?
        let custom: SimulationMaterial?
    }

    // Writes what a part is made of, a ready material by its name or one with figures of its own. Gives the edit, for
    // undo; notFound when the code has no place for it, and the page keeps it in simulation.json instead
    func material(_ asked: MaterialRequest) throws -> CodeEdit {
        let wanted = try Self.material(asked)
        guard builder.shownCurrent, builder.codeError == nil, let part = builder.report?.all.first(where: { $0.name == asked.part }) else {
            throw Refusal(.notNow, "Wait until the model is built, then choose it again")
        }
        guard let edit = MaterialCode.edit(code.texts(), owner: part.owner, now: part.material, to: wanted.code) else {
            throw Refusal(part.material == nil ? .notFound : .notNow, "Studio can't change it where it is written. Change it in the code")
        }
        guard writer.write(.init(file: edit.file, at: edit.at, remove: edit.remove, insert: edit.insert)) else {
            throw Refusal(.notNow, "The code changed in the meantime")
        }
        return edit
    }

    private static func material(_ asked: MaterialRequest) throws -> Material {
        if let own = asked.custom {
            guard own.stiffness > 0, own.stiffness.isFinite, own.strength ?? 1 > 0, (0..<0.5).contains(own.poisson), !own.name.contains(where: \.isNewline)
            else {
                throw Refusal(.badRequest, "These figures can't be right")
            }
            return .custom(own.name, stiffness: own.stiffness, strength: own.strength, poisson: own.poisson)
        }
        guard let preset = Material.presets.first(where: { $0.code == asked.preset }) else { throw Refusal(.badRequest, "bad request") }
        return preset
    }
}
