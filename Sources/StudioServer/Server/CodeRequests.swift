import StudioCore
import Foundation

// the model's code, and help with typing it
extension Requests {
    private struct Source: Encodable {
        let name, text: String
        let git: GitChanges.Lines?
    }

    // the model's files, and what isn't committed yet
    func source(_ request: Request) -> Answer {
        let changes = GitChanges(folder: project.sources).lines()
        let files = code.dates.keys.sorted().compactMap { name in
            code.text(name).map { Source(name: name, text: $0, git: changes.map { $0[name] ?? .init() }) }
        }
        return .json(files)
    }

    // the letCAD library's sources, for completion in the viewer's code
    func library(_ request: Request) -> Answer { .json(help.library) }

    // the code of a part that comes from letCAD's Parts library, shown read-only beside the model's own
    func inside(_ request: Request) -> Answer { .json(help.inside(request.query("part") ?? "", builder.report)) }

    private struct Steps: Decodable {
        let typed: [String: String]  // file: its text, for those with typing that isn't saved
    }

    func steps(_ request: Request) throws -> Answer {
        .json(help.steps(builder.report, typed: try request.decoded(Steps.self).typed))
    }

    // a part as it was after one of them
    func stepBack(_ request: Request, _ reply: @escaping Reply) throws {
        stepper.show(try request.json()) { reply($0.answer) }
    }

    // the 2D sketch of one that is flat
    func stepSketch(_ request: Request, _ reply: @escaping Reply) throws {
        stepper.draw(try request.json()) { reply($0.answer) }
    }

    // MARK: - at the caret, which is counted in UTF-16 from 0

    private struct Complete: Decodable {
        let file, text: String
        let caret: Int
    }

    func complete(_ request: Request) throws -> Answer {
        let asked = try request.decoded(Complete.self)
        return .json(help.complete(asked.text, of: asked.file, caret: asked.caret))
    }

    private struct Colors: Decodable { let file, text: String }

    func colors(_ request: Request) throws -> Answer {
        let asked = try request.decoded(Colors.self)
        return .json(help.colors(asked.text, of: asked.file))
    }

    // letCAD's names for the Mac app, which colours the code itself
    func colorNames(_ request: Request) -> Answer { .json(help.libraryNames) }

    private struct RuleCall: Decodable {
        let text: String
        let caret: Int
    }

    // the rounding or chamfer the caret is in, for ⌥-click
    func ruleCall(_ request: Request) throws -> Answer {
        let asked = try request.decoded(RuleCall.self)
        return .json(EdgeRules.call(in: asked.text, at: asked.caret))
    }

    private struct RuleEdit: Decodable {
        let text, rule: String
        let call: Int?  // where the call clicked for starts
        let selection: [Int]  // the caret, or the rule written there by the click before
    }

    // where the rule the program found goes in the code
    func ruleEdit(_ request: Request) throws -> Answer {
        let asked = try request.decoded(RuleEdit.self)
        return .json(EdgeRules.edit(asked.text, rule: asked.rule, call: asked.call, selection: asked.selection))
    }
}
