import Code2CADCore
import Foundation

// Installs what is missing of Gmsh and CalculiX with the Makefile, once the person has agreed to it on the page
final class ToolInstaller: @unchecked Sendable {
    private let queue: DispatchQueue, code2cad: URL, previews: URL
    private var current: (log: URL, process: Process, stopped: Bool)?
    private(set) var failure: String?

    init(_ queue: DispatchQueue, code2cad: URL, previews: URL) { (self.queue, self.code2cad, self.previews) = (queue, code2cad, previews) }

    var running: [Process] { [current?.process].compactMap { $0 } }

    // to do it by hand
    var command: String {
        let missing = SimulationTools.find().missing
        func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return (["make", "-C", quoted(code2cad.path)] + (missing.isEmpty ? ["simulation-tools"] : missing) + ["TOOLS=" + quoted(SimulationTools.folder.path)])
            .joined(separator: " ")
    }

    func start() throws {
        let missing = SimulationTools.find().missing
        guard current == nil, !missing.isEmpty else { return }
        failure = nil
        let log = previews.appendingPathComponent("install.txt"), process = Process()
        do {
            try FileManager.default.createDirectory(at: previews, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let output = try FileHandle(forWritingTo: log)
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["make", "--silent", "-C", code2cad.path] + missing + ["TOOLS=\(SimulationTools.folder.path)"]
            process.standardOutput = output
            process.standardError = output
            process.terminationHandler = { [self] _ in queue.async { self.ended() } }
            try process.run()
            current = (log, process, false)
        } catch {
            throw Refusal(.notNow, "The installation couldn't start: \(error.localizedDescription)")
        }
    }

    func stop() {
        current?.stopped = true
        current?.process.terminate()
    }

    private func ended() {
        guard let done = current else { return }
        current = nil
        if done.process.terminationStatus != 0 || !SimulationTools.find().ready {
            // what is half there; a tool in place is whole
            for name in ["gmsh.part", "ccx.part"] { try? FileManager.default.removeItem(at: SimulationTools.folder.appendingPathComponent(name)) }
            if !done.stopped {
                let lines = Self.lines(done.log).filter { !$0.hasPrefix("PROGRESS\t") && !$0.hasPrefix("make: ***") }
                failure = lines.isEmpty ? "It stopped without saying why" : lines.suffix(3).joined(separator: "\n")
            }
        }
        try? FileManager.default.removeItem(at: done.log)
    }

    // what it is doing, nil when it isn't running
    var step: String? {
        current.map { run in Self.lines(run.log).last { $0.hasPrefix("PROGRESS\t") }.map { String($0.dropFirst(9)) } ?? "Starting" }
    }

    private static func lines(_ log: URL) -> [Substring] { ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n") }
}
