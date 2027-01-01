import StudioCore
import Foundation

// Compiles the model's code into the programs that build it, beside whatever those are doing. The package compiles one
// thing at a time: the model's own program first, then the live one. All of it is used on the server's queue
final class Compiler: @unchecked Sendable {
    // the compile under way, for the loader; it stays until the next, to tell how long that takes
    struct Progress {
        var log: URL?
        var started = Date()
        var seconds: Double?  // that the last one took
    }

    private let queue: DispatchQueue
    private let code: ModelCode, programs: Programs
    private var process: Process?, liveProcess: Process?
    private var liveFailed: LiveSource?  // code it can't be made from, not tried again
    private var compiles = 0
    private(set) var progress = Progress()

    private var project: Project { code.project }

    init(_ queue: DispatchQueue, _ code: ModelCode, _ programs: Programs) { (self.queue, self.code, self.programs) = (queue, code, programs) }

    var isCompiling: Bool { process != nil }
    var isCompilingLive: Bool { liveProcess != nil }
    var running: [Process] { [process, liveProcess].compactMap { $0 } }

    func stop() {
        process?.terminate()
        stopLive()
    }

    private func stopLive() {
        liveProcess?.terminate()
        liveProcess = nil
    }

    // MARK: - the model's own program

    // urgent: a build waits for it. done: what is wrong with the code, or nothing; not called when another compile takes its place
    // again: after the library was of another Swift, which is only tried once
    func compile(urgent: Bool, again: Bool = false, _ done: @escaping @Sendable (String?) -> Void) throws {
        stop()
        process = nil
        compiles += 1
        let log = project.root.appendingPathComponent(".build/compile-\(project.module)-\(compiles).txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let source = code.latest, kept = CompiledCode(project)
        if let problem = try writeHarness(project, code2cad: programs.code2cad).first { throw ConfigError(problem) }
        let process = compiling(project.runnerName, log: try? FileHandle(forWritingTo: log))
        if !urgent { process.qualityOfService = .utility }  // the model is being built meanwhile, and that is waited for
        process.terminationHandler = { [self] ended in
            queue.async { [self] in
                let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
                try? FileManager.default.removeItem(at: log)
                guard ended === self.process else { return }
                self.process = nil
                progress.log = nil
                guard ended.terminationStatus == 0 else {
                    if !again, StudioLibrary(programs.code2cad).isOfAnotherSwift(text), (try? compile(urgent: urgent, again: true, done)) != nil { return }
                    return done(Self.firstError(text))
                }
                progress.seconds = Date().timeIntervalSince(progress.started)
                programs.take(source)
                kept?.keep(for: project, code2cad: programs.code2cad)
                done(nil)
            }
        }
        try process.run()
        self.process = process
        (progress.log, progress.started) = (log, Date())
    }

    // "error: /path/Cap.swift:8:24 message" or "/path/Cap.swift:8:24: error: message" becomes "Cap.swift, line 8: message"
    static func firstError(_ text: String) -> String {
        let plain = text.replacing(/\u{1B}\[[0-9;]*m/, with: "").replacing(/\u{1B}\]8;;[^\u{1B}]*\u{1B}\\/, with: "")  // colours and links
        let errors = plain.split(separator: "\n").filter { $0.contains("error: ") }
        for line in errors {
            guard let found = line.firstMatch(of: /(\w+\.swift):(\d+):\d+:? (?:error: )?(.+)/) else { continue }
            return "\(found.1), line \(found.2): \(String(found.3).components(separatedBy: ": FixIt(")[0])"
        }
        return errors.first.map { String($0.prefix(300)) } ?? "The code could not be compiled"
    }

    // MARK: - the live program

    // For the preview of numbers typed in the code and builds with them: after the model's own, and behind whatever else
    // runs. One made earlier still answers when only numbers changed since. done: it is there
    func compileLive(_ done: @escaping @Sendable () -> Void) {
        guard process == nil, liveProcess == nil, previewBody(project) != nil,
            let wanted = try? liveSource(project, code2cad: programs.code2cad), programs.live?.covers(wanted) != true, liveFailed?.covers(wanted) != true,
            let source = try? writeLive(project, code2cad: programs.code2cad)
        else { return }
        let process = compiling(project.liveName, log: nil)
        process.qualityOfService = .utility
        process.terminationHandler = { [self] ended in
            queue.async { [self] in
                guard ended === liveProcess else { return }
                liveProcess = nil
                guard ended.terminationStatus == 0 else { return liveFailed = source }  // numbers typed in this code wait for the build, as other changes do
                programs.takeLive(source)
                done()
            }
        }
        guard (try? process.run()) != nil else { return }
        liveProcess = process
    }

    private func compiling(_ program: String, log: FileHandle?) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = StudioLibrary(programs.code2cad).compiling(program, of: project)
        process.standardOutput = log ?? .nullDevice
        process.standardError = log ?? .nullDevice
        return process
    }
}
