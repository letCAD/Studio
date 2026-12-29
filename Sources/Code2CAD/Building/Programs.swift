import Code2CADCore
import Foundation

// The programs that build, preview and pick the model. Its own is compiled from its code and can be given other sizes.
// The live one can be told other numbers too, see LiveCode. An example opened ready does without them at first: one
// program has every example, see ReadyExamples. All of it is used on the server's queue
final class Programs: @unchecked Sendable {
    let code2cad: URL
    private let code: ModelCode
    private let port: UInt16
    private let ready: ReadyExamples.Example?
    private var own: Bool  // the model's own program is compiled
    private var ownLive = false
    private(set) var compiled: SizeCode  // what the program was made from
    private(set) var live: LiveSource?  // what the live program was made from, nil until there is one

    private var project: Project { code.project }

    // compiled: what the model's own program was made from, nil when there is none yet
    init(_ code: ModelCode, code2cad: URL, ready: ReadyExamples.Example?, compiled: SizeCode?, port: UInt16) {
        (self.code, self.code2cad, self.ready, self.port) = (code, code2cad, ready, port)
        own = ready == nil
        if let ready {
            self.compiled = SizeCode(ModelCode.texts(of: ready.original))
            live = previewBody(ready.original) == nil ? nil : try? liveSource(ready.original, for: code.project, code2cad: code2cad)
        } else {
            self.compiled = compiled ?? SizeCode([:])
        }
    }

    // whether the code has to be compiled before the model can be built from it
    var needCompile: Bool { !code.latest.differsOnlyInSizes(from: compiled) && toldNumbers() == nil }

    // The numbers that make the live program build the code as it is now, by their place in it: a constant that is another
    // is seen without waiting for the compile. nil when the model's own program does it, or only a compile can
    func toldNumbers() -> [String: String]? {
        guard !code.latest.differsOnlyInSizes(from: compiled), let live, let now = try? liveSource(project, code2cad: code2cad) else { return nil }
        return live.numbers(toBuild: now).map(Self.byPlace)
    }

    static func byPlace(_ numbers: [Int: String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: numbers.map { ("\($0)", $1) })
    }

    // MARK: - running them

    func setProgram(of process: Process, live: Bool = false, _ arguments: [String]) {
        process.currentDirectoryURL = project.folder
        if let ready, !(live ? ownLive : own) {
            process.executableURL = ready.program
            process.arguments = ready.arguments(for: project, code2cad: code2cad, live: live) + arguments
        } else {
            process.executableURL = live ? liveCopy : copy
            process.arguments = arguments
        }
    }

    // what a build of the model is given
    struct Build {
        let values: [String: Double]
        let folder: URL  // for what it builds
        let numbers: [String: String]?  // told to the live program, nil for the model's own
        let only: Set<String>?  // the parts to build
        let options: [String]
    }

    func setProgram(of process: Process, _ build: Build) throws {
        func file(_ name: String, _ content: some Encodable) throws -> String {
            let file = build.folder.appendingPathComponent(name)
            try JSONEncoder().encode(content).write(to: file)
            return file.path
        }
        var arguments = ["build", build.folder.path, "--params", try file("params.json", build.values)]
        arguments += ["--defaults", try file("defaults.json", code.latest.changes(from: compiled))]
        if let only = build.only { arguments += ["--only", try file("only.json", only.sorted())] }
        if let numbers = build.numbers { arguments += ["--numbers", try file("numbers.json", numbers)] }
        setProgram(of: process, live: build.numbers != nil, arguments + build.options)
    }

    // MARK: - after a compile

    // they run from copies, as the compiler may be replacing the originals
    private var copy: URL { copy(of: project.runner, "\(project.runnerName)-builder-\(port)") }
    private var liveCopy: URL { copy(of: project.live, "\(project.liveName)-\(port)") }
    private func copy(of program: URL, _ name: String) -> URL { program.deletingLastPathComponent().appendingPathComponent(name) }

    func take(_ source: SizeCode) {
        compiled = source
        own = true
        keep()
    }

    func takeLive(_ source: LiveSource) {
        live = Self.replace(liveCopy, with: project.live) ? source : nil
        if live != nil { ownLive = true }
    }

    func keep() { _ = Self.replace(copy, with: project.runner) }

    private static func replace(_ old: URL, with new: URL) -> Bool {
        try? FileManager.default.removeItem(at: old)
        return (try? FileManager.default.copyItem(at: new, to: old)) != nil
    }
}
