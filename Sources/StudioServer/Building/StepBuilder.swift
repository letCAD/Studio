import StudioCore
import Foundation

// Builds a part as it was after one of the steps of its code, to look at beside the model, see StepBack. One program has
// every step of every part: it is compiled in a copy of the package, so another step or size
// only runs it. All of it is used on the server's queue
final class StepBuilder: @unchecked Sendable {
    // the part's struct, and the step's place in its body, from 0
    struct Place: Codable, Equatable {
        let owner: String
        let step: Int
        var off: [Int]?  // the steps it is made without; nil: those that are off in the code
        var move: StepMove.Asked?  // with a step moved, which the code doesn't have yet; the others are counted in the new order
    }

    struct Asked: Decodable {
        let at: Place?  // nil only compiles, so the first click doesn't wait for that
        let values: [String: Double]  // the sizes shown
    }

    struct Answer: Encodable {
        struct Part: Encodable {
            let name, file: String
            let edges: String?
        }
        let base: String  // where the parts' files are
        let parts: [Part]
        let problems: [String]  // what couldn't be made, of this step and those before
        let flat: Bool  // there is only a sketch yet
        let needed: Bool  // a step that is off is in it all the same: without it there is no solid
    }
    typealias Done = @Sendable (Result<Answer?, Refusal>) -> Void

    private let queue: DispatchQueue, builder: Builder, folder: URL, copy: URL, code2cad: URL
    private var made: (code: SizeCode, project: Project, noEyes: String?)?  // what the program is of, and why no step of it can be off
    private var failed: (code: SizeCode, problem: String)?
    private var compiling: (code: SizeCode, turn: Int, process: Process?, waiting: [@Sendable (Refusal?) -> Void])?
    private var current: (turn: Int, process: Process, done: Done)?
    private var drawing: (turn: Int, process: Process, done: Drawn)?
    private var turns = 0
    private var kept: [(key: Key, folder: URL, answer: Answer)] = []  // built already, the last ones

    private struct Key: Equatable {
        let place: Place
        let sizes: [String: Double]
        let parts: [String]
    }

    // copy: stays when the viewer is closed, for the next one
    init(_ queue: DispatchQueue, _ builder: Builder, in folder: URL, copy: URL, code2cad: URL) {
        (self.queue, self.builder, self.folder, self.copy, self.code2cad) = (queue, builder, folder, copy, code2cad)
    }

    var running: [Process] { [compiling?.process, current?.process, drawing?.process].compactMap { $0 } }

    private static let stopped = Refusal(.notNow, "stopped")

    // MARK: - what the page asks for

    func show(_ asked: Asked, _ done: @escaping Done) {
        if asked.at != nil { stopBuild() }
        ready(asked.at?.move) { [self] problem in
            if let problem { return done(.failure(problem)) }
            guard let place = asked.at else { return done(.success(nil)) }
            stopBuild()
            do { try build(place, asked.values, done) } catch { done(.failure(error as? Refusal ?? .init(.broken, "\(error)"))) }
        }
    }

    // the program that answers for the part at that step, and the sizes in newer code than its own
    func setProgram(of process: Process, _ arguments: [String], at place: Place) throws -> [String: Double] {
        guard let made, case let now = try code(eyes: made.noEyes == nil, place.move), now.differsOnlyInSizes(from: made.code) else { throw Refusal(.notNow, "compiling") }
        let inCode = StepOff.off(place.owner, in: try texts(place.move)), off = made.noEyes == nil ? place.off ?? inCode : []
        if let why = made.noEyes, let asked = place.off, asked != inCode { throw Refusal(.impossible, "The steps of this model can't be switched off: \(why)") }
        process.executableURL = made.project.runner
        process.arguments = arguments
        process.currentDirectoryURL = made.project.folder
        process.environment = ProcessInfo.processInfo.environment.merging([StepBack.asking: StepBack.asked(place.owner, place.step, off: off)]) { $1 }
        return now.changes(from: made.code)
    }

    func stop() {
        stopCompile()
        stopBuild()
        stopDrawing()
    }

    // MARK: - its program

    // the model's code as the program has it: a step that is commented out by its eye is in it, so that needs no compile
    private func code(eyes: Bool, _ move: StepMove.Asked? = nil) throws -> SizeCode {
        let texts = try texts(move)
        guard eyes, texts.contains(where: { $0.value.contains("/* off: ") }) else {
            return move == nil ? builder.code.latest : SizeCode(builder.code.texts().merging(texts) { $1 })
        }
        return SizeCode(builder.code.texts().merging(StepOff.uncovered(texts)) { $1 })
    }

    // the Swift files, with that step moved
    private func texts(_ move: StepMove.Asked?) throws -> [String: String] {
        guard let move else { return builder.code.swiftTexts }
        do { return try StepMove.moved(move, in: builder.code.swiftTexts) } catch { throw Refusal(.notNow, "\(error)") }
    }

    private func ready(_ move: StepMove.Asked? = nil, _ then: @escaping @Sendable (Refusal?) -> Void) {
        let now: SizeCode, asMade: SizeCode
        do { (now, asMade) = (try code(eyes: true, move), try code(eyes: made?.noEyes == nil, move)) } catch { return then(error as? Refusal ?? .init(.broken, "\(error)")) }
        if let made, asMade.differsOnlyInSizes(from: made.code) { return then(nil) }
        if let failed, now.differsOnlyInSizes(from: failed.code) { return then(.init(.impossible, failed.problem)) }
        guard compiling.map({ now.differsOnlyInSizes(from: $0.code) }) != true else {
            compiling?.waiting.append(then)
            return
        }
        stopCompile()
        turns += 1
        compiling = (now, turns, nil, [then])
        start(turns, move, noEyes: nil)
    }

    // noEyes: what Swift said about the code with every step in a switch of its own. Without those it still steps back
    private func start(_ turn: Int, _ move: StepMove.Asked?, noEyes: String?) {
        let project = builder.project, copy = self.copy, code2cad = code2cad
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let result = Result { try Self.write(project, to: copy, move, eyes: noEyes == nil, code2cad: code2cad) }
            queue.async { [self] in
                guard compiling?.turn == turn else { return }
                switch result {
                case .failure(let error): compiled("\(error)", nil)
                case .success(let (project, code)): compile(project, code, turn, move, noEyes)
                }
            }
        }
    }

    // the package with every step in its code, and the code as it was
    private static func write(_ project: Project, to copy: URL, _ move: StepMove.Asked?, eyes: Bool, code2cad: URL) throws -> (Project, SizeCode) {
        let made = try AskPreview.copy(project, to: copy)
        let written = made.texts(), texts = try move.map { try StepMove.moved($0, in: written) } ?? written, all = ModelCode.texts(of: made).merging(texts) { $1 }
        let code = SizeCode(eyes ? all.merging(StepOff.uncovered(texts)) { $1 } : all)
        let marked = eyes ? StepSketch.marked(StepOff.uncovered(texts)) : texts
        for (name, text) in StepBack.switching(marked, eyes: eyes, path: { project.sources.appendingPathComponent($0).path }) where text != written[name] {
            try text.write(to: made.sources.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        try StepBack.choosing.write(to: made.sources.appendingPathComponent(StepBack.choosingFile), atomically: true, encoding: .utf8)
        if let first = try writeHarness(made, code2cad: code2cad).first { throw ConfigError(first) }
        return (made, code)
    }

    private func compile(_ project: Project, _ code: SizeCode, _ turn: Int, _ move: StepMove.Asked?, _ noEyes: String?, again: Bool = false) {
        made = nil  // it is written over
        forget()
        let log = folder.appendingPathComponent("steps-compile.txt"), process = Process()
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try? FileHandle(forWritingTo: log)
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = StudioLibrary(code2cad).compiling(project.runnerName, of: project)
        (process.standardOutput, process.standardError) = (output, output)
        process.terminationHandler = { [self] ended in
            let well = ended.terminationStatus == 0
            queue.async { [self] in
                guard compiling?.turn == turn else { return }
                let said = well ? "" : (try? String(contentsOf: log, encoding: .utf8)) ?? ""
                if !again, StudioLibrary(code2cad).isOfAnotherSwift(said) { return compile(project, code, turn, move, noEyes, again: true) }
                let problem = well ? nil : Compiler.firstError(said)
                // the code itself may be fine
                if let problem, noEyes == nil { return start(turn, move, noEyes: problem) }
                if well { made = (code, project, noEyes) }
                compiled(problem, code)
            }
        }
        do {
            try process.run()
            compiling?.process = process
        } catch { compiled("\(error)", nil) }
    }

    private func compiled(_ problem: String?, _ code: SizeCode?) {
        guard let done = compiling else { return }
        compiling = nil
        failed = problem.flatMap { problem in code.map { ($0, problem) } }
        for then in done.waiting { then(problem.map { .init(.impossible, $0) }) }
    }

    private func stopCompile() {
        guard let old = compiling else { return }
        compiling = nil
        old.process?.terminate()
        for then in old.waiting { then(Self.stopped) }
    }

    // MARK: - one step

    private func build(_ place: Place, _ values: [String: Double], _ done: @escaping Done) throws {
        let names = (builder.report?.all ?? []).filter { $0.owner == place.owner }.map(\.name).sorted()
        guard !names.isEmpty else { throw Refusal(.notNow, "Wait until the model is built, then try again") }
        guard StepBack.count(place.owner, in: builder.code.swiftTexts) > place.step, place.step >= 0 else {
            throw Refusal(.notNow, "The code changed in the meantime")
        }
        var place = place
        place.off = try (place.off ?? StepOff.off(place.owner, in: texts(place.move))).sorted()
        let key = Key(place: place, sizes: builder.code.latest.defaults.merging(values) { $1 }, parts: names)
        if let known = kept.first(where: { $0.key == key }) { return done(.success(known.answer)) }

        turns += 1
        let turn = turns, out = folder.appendingPathComponent("step-\(turn)-\(Int(Date().timeIntervalSince1970))"), process = Process()
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        func file(_ name: String, _ content: some Encodable) throws -> String {
            let file = out.appendingPathComponent(name)
            try JSONEncoder().encode(content).write(to: file)
            return file.path
        }
        let newer = try setProgram(of: process, [], at: place)
        process.arguments = [
            "build", out.path, "--draft", "--params", try file("params.json", values), "--defaults", try file("defaults.json", newer), "--only",
            try file("only.json", names),
        ]
        let log = out.appendingPathComponent("log.txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        (process.standardOutput, process.standardError) = (output, output)
        process.terminationHandler = { [self] _ in
            queue.async { [self] in
                guard current?.turn == turn else {
                    try? FileManager.default.removeItem(at: out)
                    return
                }
                current = nil
                let said = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
                guard let report = Report.read(in: out) else {
                    let why = said.last { $0.hasPrefix("FAILED: ") }.map { String($0.dropFirst(8)) } ?? "The build crashed"
                    return done(.failure(.init(.impossible, why.hasPrefix("exportFailed") ? "Nothing is left of the solid, or it is broken" : why)))
                }
                let answer = Answer(
                    base: Served.address(of: out), parts: report.all.map { .init(name: $0.name, file: $0.file, edges: $0.edges) },
                    problems: StepProblems.of(report.problems + report.notes), flat: said.contains(StepBack.isFlat), needed: said.contains(StepBack.isNeeded))
                kept.append((key, out, answer))
                if kept.count > 40 { builder.removeLater(kept.removeFirst().folder) }
                done(.success(answer))
            }
        }
        try process.run()
        current = (turn, process, done)
    }

    private func stopBuild() {
        guard let old = current else { return }
        current = nil
        old.process.terminate()
        old.done(.failure(Self.stopped))
    }

    // MARK: - the 2D sketch of a step

    struct Sketch: Decodable {
        let at: StepSketch.Place
        let values: [String: Double]
        let typed: [String: String]  // file: its text, for those with typing that isn't saved
    }

    struct Drawing: Encodable {
        let sketches: [[StepSketch.Side]]  // more than one when it is another each time it is made
        let points: [[OutlinePoint]]  // of each, as the code has them, when it is drawn from point to point
        let isMore: Bool  // and there are others
        let isOlder: Bool  // of the saved code: what is typed needs a compile
    }
    typealias Drawn = @Sendable (Result<Drawing, Refusal>) -> Void

    func draw(_ asked: Sketch, _ done: @escaping Drawn) {
        ready { [self] problem in
            if let problem { return done(.failure(problem)) }
            do { try drawNow(asked, done) } catch { done(.failure(error as? Refusal ?? .init(.broken, "\(error)"))) }
        }
    }

    private func drawNow(_ asked: Sketch, _ done: @escaping Drawn) throws {
        guard let made else { throw Refusal(.notNow, "compiling") }
        if let why = made.noEyes { throw Refusal(.impossible, "The sketches of this model can't be shown: \(why)") }
        let saved = builder.code.texts()
        func code(_ texts: [String: String]) -> SizeCode { SizeCode(texts.merging(StepOff.uncovered(texts.filter { $0.key.hasSuffix(".swift") })) { $1 }) }
        let typed = code(saved.merging(asked.typed.filter { saved[$0.key] != nil }) { $1 }), isOlder = !typed.differsOnlyInSizes(from: made.code)
        let texts = StepOff.uncovered(builder.code.swiftTexts)
        guard StepSketch.has(asked.at, in: texts) else { throw Refusal(.notNow, "The code has other shapes now, click the step again") }

        stopDrawing()
        turns += 1
        let turn = turns, process = Process(), input = Pipe(), log = folder.appendingPathComponent("sketch-\(turn).txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        process.executableURL = made.project.runner
        process.arguments = ["sketch"]  // it only describes the model, so nothing but the outline is made
        process.currentDirectoryURL = made.project.folder
        process.environment = ProcessInfo.processInfo.environment.merging([StepSketch.asking: StepSketch.asked(asked.at)]) { $1 }
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        process.terminationHandler = { [self] ended in
            let well = ended.terminationStatus == 0
            queue.async { [self] in
                let said = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
                try? FileManager.default.removeItem(at: log)
                guard drawing?.turn == turn else { return }
                drawing = nil
                let sketches = said.compactMap(StepSketch.sides), drawn = sketches.filter { !$0.isEmpty }
                guard !drawn.isEmpty else {
                    return done(.failure(.init(.impossible, !well ? "The sketch can't be drawn, the model stopped" : sketches.isEmpty ? "The model doesn't use this sketch with these sizes" : "This sketch can't be made with these sizes")))
                }
                let points = OutlinePoint.all(asked.at, in: texts)
                done(.success(Drawing(sketches: drawn, points: drawn.map { OutlinePoint.placed(points, on: $0) }, isMore: drawn.count >= StepSketch.most, isOlder: isOlder)))
            }
        }
        struct Line: Encodable { let values, defaults: [String: Double] }
        let line = try JSONEncoder().encode(Line(values: asked.values, defaults: (isOlder ? try self.code(eyes: true) : typed).changes(from: made.code)))
        try process.run()
        drawing = (turn, process, done)
        try? input.fileHandleForWriting.write(contentsOf: line + Data("\n".utf8))
        try? input.fileHandleForWriting.close()
    }

    private func stopDrawing() {
        guard let old = drawing else { return }
        drawing = nil
        old.process.terminate()
        old.done(.failure(Self.stopped))
    }

    private func forget() {
        for old in kept { builder.removeLater(old.folder) }
        kept = []
    }
}
