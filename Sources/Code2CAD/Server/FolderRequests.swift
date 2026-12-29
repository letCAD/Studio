import Code2CADCore
import Foundation
import Thumbnails

// the folders around the model, and opening another one
extension Requests {
    private struct Folders: Encodable {
        let current: String
        let top: Folder?
        let changes: [String: String]?  // path: M changed, A added, U not in git yet, D deleted
    }

    func folders(_ request: Request) -> Answer {
        let top = opener.top
        return .json(Folders(current: project.folder.standardizedFileURL.path, top: modelTree(top), changes: GitChanges(folder: top).files()))
    }

    // any code file in the tree, shown read-only beside the model's own
    func file(_ request: Request) throws -> Answer {
        guard let file = request.query("path").flatMap(opener.inTree), treeFiles.contains(file.pathExtension),
            let text = try? String(contentsOf: file, encoding: .utf8)
        else {
            throw Refusal(.notFound, "not found")
        }
        return .text(text)
    }

    // a file or folder of the tree, selected in a window of the file manager
    func reveal(_ request: Request) throws -> Answer {
        guard let path = try? request.json("path"), let file = opener.inTree(path) ?? opener.top(at: path), FileManager.default.fileExists(atPath: file.path)
        else {
            throw Refusal(.notFound, "not found")
        }
        Desktop.reveal(file)
        return .done()
    }

    func thumbnail(_ request: Request, _ reply: @escaping Reply) {
        Thumbnail.answer(request.target, under: opener.top) { png in
            reply(png.map { Answer(type: "image/png", data: $0) } ?? .text("no picture", status: 404))
        }
    }

    func recent(_ request: Request) -> Answer {
        let current = project.folder.standardizedFileURL.path
        return .json(NewProject.recent(code2cad: builder.programs.code2cad).filter { $0.path != current })
    }

    // MARK: - another model

    func open(_ request: Request, _ reply: @escaping Reply) throws {
        guard let path = try? request.json("path"), Opener.canOpen else { throw Refusal(.badRequest, "not a model") }
        opener.open(URL(fileURLWithPath: path)) { reply($0.answer) }
    }

    // the start page, for a new project or an example
    func openStart(_ request: Request) throws -> Answer {
        try request.needJSON()
        guard Opener.canOpen else { throw Request.bad }
        try opener.openStartPage()
        return .done()
    }

    // in the computer's own window, which can stay open for long
    func chooseFolder(_ request: Request, _ reply: @escaping Reply) throws {
        try request.needJSON()
        DispatchQueue.global().async { reply(.json(Code2CADCore.chooseFolder())) }
    }
}
