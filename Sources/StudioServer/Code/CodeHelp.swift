import StudioCore
import Foundation
import enum LetCAD.Picking

// where letCAD was when this was compiled, or in Studio's own checkout when that was on another computer, see ReadyExamples
func letCADSources(_ code2cad: URL) -> URL {
    FileManager.default.fileExists(atPath: Picking.sources.path) ? Picking.sources : code2cad.appendingPathComponent(".build/checkouts/letCAD/Sources/LetCAD")
}

// What the code pane needs to know of the code: its colours, what can be typed next, and letCAD's own code. letCAD's
// names are read from its sources, once. All of it is used on the server's queue
final class CodeHelp: @unchecked Sendable {
    private let code: ModelCode
    private let letCAD: URL, parts: URL  // the libraries' sources
    lazy var libraryNames = SwiftColors.library(Self.files(letCAD).map(\.text) + Self.files(parts).map(\.text))
    private lazy var symbols = Completion.symbols(Self.files(letCAD).map(\.text))

    init(_ code: ModelCode, code2cad: URL) {
        self.code = code
        letCAD = letCADSources(code2cad)
        parts = letCAD.deletingLastPathComponent().appendingPathComponent("Parts")
    }

    // MARK: - as it is typed

    // what each name of the code is, for its colour as in Xcode
    func colors(_ text: String, of file: String) -> [SwiftColors.Span] {
        SwiftColors.spans(text, names: libraryNames.adding(SwiftColors.model(others(than: file))))
    }

    func complete(_ text: String, of file: String, caret: Int) -> Completion.Answer? {
        Completion.suggest(text, caret: caret, texts: [text] + others(than: file), symbols: symbols)
    }

    private func others(than file: String) -> [String] {
        code.swiftTexts.filter { $0.key != file }.sorted { $0.key < $1.key }.map(\.value)
    }

    // What each part's code does, step by step. typed: the files with typing that isn't saved
    func steps(_ report: Report?, typed: [String: String]) -> [CodeSteps.Part] {
        let texts = code.swiftTexts.merging(typed.filter { code.has($0.key) }) { $1 }
        var parts = CodeSteps.parts(texts: texts, layers: (report?.layers ?? []).map { ($0.label, $0.file, $0.find) })
        for i in parts.indices {
            guard let steps = StepBack.steps(parts[i].owner, in: texts), steps.count > 1 else { continue }
            (parts[i].steps, parts[i].back) = (steps, true)
        }
        return StepSketch.placed(parts, in: texts)
    }

    // MARK: - letCAD's code

    struct File: Encodable { let name, text: String }

    var library: [File] { Self.files(letCAD) }

    // the code of a part that comes from letCAD's Parts library
    func inside(_ part: String, _ report: Report?) -> LibraryCode? {
        let owner = report?.all.first { $0.name == part }?.owner
        let model = code.swiftTexts.sorted { $0.key < $1.key }.map(\.value)
        return LibraryCode.find(part, owner: owner, model: model, library: Self.files(parts).map { ($0.name, $0.text) })
    }

    private static func files(_ folder: URL) -> [File] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
        return names.compactMap { name in (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)).map { File(name: name, text: $0) } }
    }
}
