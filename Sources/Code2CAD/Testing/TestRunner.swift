import Code2CADCore
import Foundation
import struct LetCAD.Material

// Tests how far a part bends, with Gmsh and CalculiX, one at a time. All of it is used on the server's queue
final class TestRunner: @unchecked Sendable {
    struct Progress: Encodable {
        let id: String  // of the test
        let step: String
        let answers: Int  // so far, the last of them in result.json; closer ones follow
    }

    // the tests in simulation.json, and whether Gmsh and CalculiX are here
    struct Page: Encodable {
        let file: SimulationFile
        let error: String?
        let tools: SimulationTools
        let folder: String  // where the tools are installed
        let install: String  // the same by hand
        let installing: String?
        let installFailure: String?
        let presets: [PartMaterial]
    }

    private let queue: DispatchQueue, builder: Builder
    let installer: ToolInstaller
    private var current: (id: String, folder: URL, process: Process)?
    private var tests = 0

    private var project: Project { builder.project }

    init(_ queue: DispatchQueue, _ builder: Builder) {
        (self.queue, self.builder) = (queue, builder)
        installer = ToolInstaller(queue, code2cad: builder.programs.code2cad, previews: builder.previews)
    }

    var running: [Process] { [current?.process].compactMap { $0 } + installer.running }

    var page: Page {
        var file = SimulationFile(), problem: String?
        do { file = try SimulationFile.load(project.folder) } catch { problem = "\(error)" }
        return Page(
            file: file, error: problem, tools: .find(), folder: SimulationTools.folder.path, install: installer.command,
            installing: installer.step, installFailure: installer.failure, presets: Material.presets.map(PartMaterial.init))
    }

    // saved only if the file still says what the page read
    func save(_ new: SimulationFile, over old: SimulationFile) throws {
        guard let now = try? SimulationFile.load(project.folder), now == old, (try? new.save(project.folder)) != nil else {
            throw Refusal(.notNow, "simulation.json was changed elsewhere")
        }
    }

    // MARK: - one test

    // `c2c simulate` in a process of its own, on copies of the part's files, so that the model can be rebuilt meanwhile.
    // Gives the folder its result.json will be in
    func start(_ id: String) throws -> URL {
        guard current == nil else { throw Refusal(.notNow, "Another test is running") }
        let command = try command()
        guard let file = try? SimulationFile.load(project.folder), let test = file.tests.first(where: { $0.id == id }) else {
            throw Refusal(.notNow, "The test isn't in simulation.json")
        }
        guard let exact = builder.exactFiles, let report = builder.report else { throw Refusal(.notNow, "Wait for the exact model, then run it again") }
        let parts = try TestedParts(test, in: report, file)
        tests += 1
        let folder = builder.previews.appendingPathComponent("simulate-\(tests)")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(parts.job(from: exact, in: folder)).write(to: folder.appendingPathComponent("job.json"))
            current = (id, folder, try run(command, in: folder))
            return folder
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw Refusal(.notNow, "The test couldn't start: \(error.localizedDescription)")
        }
    }

    func stop() { current?.process.terminate() }

    private func command() throws -> String {
        let environment = ProcessInfo.processInfo.environment
        guard let command = environment["CODE2CAD_COMMAND"] else { throw Refusal(.notNow, "Start the viewer with letcad to run tests") }
        // the viewer is compiled from the current files with each project, c2c only by `make install`: after a `git pull` it can be older
        guard environment["CODE2CAD_SIMULATES"] != nil else {
            throw Refusal(
                .notNow,
                "The letcad command is older than Studio and can't run tests. Run make install in \(builder.programs.code2cad.path), then start Studio again")
        }
        return command
    }

    private func log(_ folder: URL) -> URL { folder.appendingPathComponent("steps.txt") }

    private func run(_ command: String, in folder: URL) throws -> Process {
        FileManager.default.createFile(atPath: log(folder).path, contents: nil)
        let process = Process(), output = try FileHandle(forWritingTo: log(folder))
        process.executableURL = URL(fileURLWithPath: command)
        process.arguments = ["simulate", folder.path]
        process.standardOutput = output
        process.standardError = output
        process.terminationHandler = { [self] _ in queue.async { self.ended(folder) } }
        try process.run()
        return process
    }

    // only the answer is kept, for the page to load; the mesh and the solver's files are large
    private func ended(_ folder: URL) {
        guard current?.folder == folder else { return }
        current = nil
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name != "result.json" {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    var progress: Progress? {
        current.map { run in
            let lines = ((try? String(contentsOf: log(run.folder), encoding: .utf8)) ?? "").split(separator: "\n")
            let step = lines.last { $0.hasPrefix("PROGRESS\t") }.map { String($0.dropFirst(9)) }
            return Progress(id: run.id, step: step ?? "Starting", answers: lines.count { $0.hasPrefix("ANSWER\t") })
        }
    }
}

// what a test needs of the model: the part, what it's made of, and the parts around it
private struct TestedParts {
    let test: SimulationTest
    let part: Report.Part, others: [Report.Part]
    let material: SimulationMaterial
    let materials: [String: SimulationMaterial]  // chosen on the page, for parts whose code says none

    init(_ test: SimulationTest, in report: Report, _ file: SimulationFile) throws {
        (self.test, materials) = (test, file.materials)
        guard let part = report.all.first(where: { $0.name == test.part }) else { throw Self.missing(test.part) }
        self.part = part
        others = report.all.filter { $0.name != test.part }
        guard let material = Self.material(part, file.materials) else { throw Refusal(.notNow, "Choose what \(test.part) is made of") }
        self.material = material
        if let clear = test.clear, !report.all.contains(where: { $0.name == clear }) { throw Self.missing(clear) }
    }

    private static func missing(_ part: String) -> Refusal { Refusal(.notNow, "There is no part called \(part) in the model shown") }

    private static func material(_ part: Report.Part, _ chosen: [String: SimulationMaterial]) -> SimulationMaterial? {
        part.material.map { SimulationMaterial($0.name, stiffness: $0.stiffness, strength: $0.strength, poisson: $0.poisson) } ?? chosen[part.name]
    }

    // exact: where the model's files are, which are copied
    func job(from exact: URL, in folder: URL) throws -> SimulationJob {
        func copy(_ part: Report.Part, _ name: String) throws -> (step: String, stl: String) {
            let files = FileManager.default, stl = folder.appendingPathComponent("\(name).stl")
            let step = part.file.replacingOccurrences(of: "stl/", with: "step/", options: .anchored)
                .replacingOccurrences(of: ".stl", with: ".step", options: [.anchored, .backwards])
            try files.copyItem(at: exact.appendingPathComponent(step), to: folder.appendingPathComponent("\(name).step"))
            try files.copyItem(at: exact.appendingPathComponent(part.file), to: stl)
            return ("\(name).step", stl.path)
        }
        let given = try copy(part, "given")
        let around = try others.enumerated().map { i, other in
            let copied = try copy(other, "other-\(i)")
            return SimulationJob.Other(name: other.name, step: copied.step, stl: copied.stl, material: Self.material(other, materials))
        }
        return SimulationJob(step: given.step, stl: given.stl, others: around, test: test, material: material)
    }
}
