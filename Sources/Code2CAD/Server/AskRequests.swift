import Code2CADCore
import Foundation

// parts described in words, see Asker
extension Requests {
    func askPage(_ request: Request, _ reply: @escaping Reply) { asker.page { reply(.json($0)) } }

    // the page has saved what was typed first
    func ask(_ request: Request) throws -> Answer {
        let prompt = try request.json("prompt")
        guard !prompt.allSatisfy(\.isWhitespace), prompt.count < 20_000 else { throw Refusal(.notNow, "Say what you want in a few words") }
        guard !asker.isWorking else { throw Refusal(.notNow, "It is still writing") }
        var files: [String: String] = [:]
        for path in code.swiftFiles() where (path as NSString).lastPathComponent != "main.swift" {
            guard let file = code.sameBytes(path) else { throw Refusal(.notNow, "\((path as NSString).lastPathComponent) can't be read") }
            files[String(path.dropFirst(code.folder.count + 1))] = file.text
        }
        asker.start(prompt, files, project: project, code2cad: builder.programs.code2cad, folder: code.folder, scratch: builder.previews)
        return .done()
    }

    func stopAsking(_ request: Request) throws -> Answer {
        try request.needJSON()
        asker.stop()
        return .done()
    }

    func clearAsking(_ request: Request) throws -> Answer {
        try request.needJSON()
        asker.clear()
        return .done()
    }

    func askSettings(_ request: Request, _ reply: @escaping Reply) throws {
        asker.change(try request.json()) { problem in reply(.text(problem ?? "", status: problem == nil ? 200 : 409)) }
    }

    // what the key can use
    func askModels(_ request: Request, _ reply: @escaping Reply) {
        asker.models { names, problem in reply(problem.map { .text($0, status: 409) } ?? .json(names)) }
    }
}
