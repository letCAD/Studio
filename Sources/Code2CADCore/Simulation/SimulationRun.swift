import Foundation

// Gmsh makes the mesh and CalculiX solves it. Both are under the GPL, so Studio only starts them as programs of their
// own and reads the files they write: nothing of them is in Studio, and it works without them
public struct SimulationTools: Codable, Equatable, Sendable {
    public var gmsh: String?
    public var ccx: String?
    public var ready: Bool { gmsh != nil && ccx != nil }

    // where `make simulation-tools` puts them, or CODE2CAD_TOOLS
    public static let folder = ProcessInfo.processInfo.environment["CODE2CAD_TOOLS"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("code2CAD/tools")

    // the Makefile's targets that install the ones that aren't here
    public var missing: [String] { [gmsh == nil ? "gmsh-tool" : nil, ccx == nil ? "calculix-tool" : nil].compactMap { $0 } }

    // CODE2CAD_GMSH and CODE2CAD_CCX first, then the folder above, the PATH, and where Homebrew and Gmsh's own app are
    public static func find(_ environment: [String: String] = ProcessInfo.processInfo.environment, folder: URL = folder) -> SimulationTools {
        let path = (environment["PATH"] ?? "").split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin"]
        func first(_ given: String?, _ tool: String, _ names: [String], _ more: [String] = []) -> String? {
            let places = [given].compactMap { $0 } + names.map { folder.appendingPathComponent("\(tool)/bin/\($0)").path } + path.flatMap { p in names.map { "\(p)/\($0)" } } + more
            return places.first { FileManager.default.isExecutableFile(atPath: $0) }
        }
        return SimulationTools(gmsh: first(environment["CODE2CAD_GMSH"], "gmsh", ["gmsh"], ["/Applications/Gmsh.app/Contents/MacOS/gmsh"]),
                               ccx: first(environment["CODE2CAD_CCX"], "ccx", ["ccx"] + (18...30).reversed().map { "ccx_2.\($0)" }))
    }
}

public final class SimulationRun: @unchecked Sendable {
    private let folder: URL, job: SimulationJob, tools: SimulationTools
    private let progress: (String) -> Void
    private let lock = NSLock()
    private var running: Process?
    private var stopped = false

    public init(_ folder: URL, tools: SimulationTools, progress: @escaping (String) -> Void) throws {
        (self.folder, self.tools, self.progress) = (folder, tools, progress)
        job = try JSONDecoder().decode(SimulationJob.self, from: Data(contentsOf: folder.appendingPathComponent("job.json")))
    }

    // ends the program under way too, which would go on by itself
    public func stop() {
        lock.withLock { stopped = true; running?.terminate() }
    }

    public func run() -> SimulationResult {
        let start = Date()
        var result: SimulationResult
        do { result = try solve() } catch {
            result = SimulationResult()
            result.error = "\(error)"
            result.unclear = (error as? SimulationError)?.unclear
        }
        result.seconds = Date().timeIntervalSince(start)
        return result
    }

    private func solve() throws -> SimulationResult {
        guard let gmsh = tools.gmsh, let ccx = tools.ccx else { throw SimulationError("Gmsh and CalculiX aren't both installed") }
        let m = job.material
        guard m.stiffness > 0, m.strength > 0, (0..<0.5).contains(m.poisson) else { throw SimulationError("The material's figures can't be right") }
        let part = Self.triangles(job.stl)
        guard !part.isEmpty else { throw SimulationError("The part has no mesh to measure") }
        let box = Box3(part.flatMap { [$0.a, $0.b, $0.c] }), long = box.size.length
        // tetrahedra about as big as the part is thick
        let volume = abs(part.reduce(0.0) { $0 + $1.a.dot($1.b.cross($1.c)) }) / 6, area = part.reduce(0.0) { $0 + $1.across.length } / 2
        var size = min(long / 10, max(long / 60, 1.2 * SimulationProblem.thickness(volume: volume, area: area))) * (job.test.fine == true ? 0.5 : 1)
        let spots = (job.test.held + job.test.presses.flatMap { [$0.at, $0.opposite].compactMap { $0 } }).compactMap { place in
            place.radius.flatMap { r in place.isWhole && r > 0 ? (point: Box3(place.box).moved(V3(place.point), to: box), radius: r) : nil }
        }
        let others = job.others.mapValues(Self.triangles)

        // threads and slivers can make a mesh cross itself, which a finer one doesn't
        var last: Error = SimulationError("Gmsh couldn't make a mesh of the part")
        for attempt in 1...4 {
            defer { size /= 1.5 }
            do {
                progress(attempt == 1 ? "Making the mesh" : "Making a finer mesh, try \(attempt)")
                func make(_ size: Double, light: Bool) throws -> SimulationMesh {
                    try gmshScript(step: job.step, size: size, light: light, spots: spots).write(to: folder.appendingPathComponent("part.geo"), atomically: true, encoding: .utf8)
                    let meshFile = folder.appendingPathComponent("part.msh")
                    try? FileManager.default.removeItem(at: meshFile)
                    try start(gmsh, ["part.geo", "-3", "-format", "msh22", "-o", "part.msh"])
                    guard let data = try? Data(contentsOf: meshFile) else { throw SimulationError("Gmsh couldn't make a mesh of the part") }
                    let mesh = try SimulationMesh(data)
                    let filled = mesh.elements.reduce(0.0) { sum, e in
                        let p = e.prefix(4).map { mesh.points[$0] }
                        return sum + (p[1] - p[0]).dot((p[2] - p[0]).cross(p[3] - p[0])) / 6
                    }
                    guard abs(filled - volume) < 0.05 * volume else { throw SimulationError("Gmsh's mesh doesn't fill the part") }
                    return mesh
                }
                var mesh = try make(size, light: false), coarser = false
                if mesh.elements.count > Self.many {
                    progress("Making a lighter mesh")
                    // one that fails is no better than the heavy one
                    if let lighter = try unlessStopped({ try make(size, light: true) }), lighter.elements.count < mesh.elements.count { mesh = lighter }
                    // thicker than the walls, which these pieces with points in their middles can still bend with
                    for more in [1.5, 2.25] where !Self.fits(mesh.elements.count) {
                        if let lighter = try unlessStopped({ try make(size * more, light: true) }), lighter.elements.count < mesh.elements.count { (mesh, coarser) = (lighter, true) }
                    }
                }
                let problem = try SimulationProblem(mesh, test: job.test, material: m, box: box)

                guard Self.fits(mesh.elements.count) else {
                    throw SimulationError("This needs \(mesh.elements.count.formatted(.number.locale(Locale(identifier: "en_US")))) pieces, too many for this Mac's memory\(job.test.fine == true ? ". Turn off Finer mesh" : "")")
                }
                progress("Solving \(mesh.elements.count.formatted(.number.locale(Locale(identifier: "en_US")))) pieces")
                try problem.input().write(to: folder.appendingPathComponent("part.inp"), atomically: true, encoding: .utf8)
                let answer = folder.appendingPathComponent("part.frd")
                try? FileManager.default.removeItem(at: answer)
                let said = try start(ccx, ["part"])
                guard !said.contains("*ERROR"), let data = try? Data(contentsOf: answer) else { throw SimulationError("CalculiX couldn't solve it: \(Self.firstError(said))") }
                var result = try problem.result(problem.read(data), test: job.test, others: others)
                if coarser { result.notes.append("The mesh is coarser than it should be, to fit this Mac's memory, so take these figures as rough") }
                return result
            } catch let error as SimulationError where !error.unclear.isEmpty || isStopped {
                throw error
            } catch { last = error }
            // what a finer mesh can't help
            if let e = last as? SimulationError, !(e.description.hasPrefix("Gmsh") || e.description.hasPrefix("CalculiX")) { throw e }
        }
        throw last
    }

    // bytes CalculiX takes, from one run: 4.3 GB for 90,000 pieces, and growing faster than they do
    static func memory(for elements: Int) -> Double { 4.3e9 * pow(Double(elements) / 90_000, 1.35) }

    private static func fits(_ elements: Int) -> Bool { memory(for: elements) < Double(ProcessInfo.processInfo.physicalMemory) / 2 }

    // from here on a lighter mesh is tried: this many take about half a minute
    private static let many = 80_000

    // nil when it fails for another reason than being stopped
    private func unlessStopped<T>(_ make: () throws -> T) throws -> T? {
        do { return try make() } catch { if isStopped { throw error }; return nil }
    }

    private var isStopped: Bool { lock.withLock { stopped } }

    private static func triangles(_ stl: String) -> [Triangle] {
        let n = STL.read((try? Data(contentsOf: URL(fileURLWithPath: stl))) ?? Data()).map(Double.init)
        return stride(from: 0, to: n.count - 8, by: 9).map { Triangle(a: V3(n[$0], n[$0 + 1], n[$0 + 2]), b: V3(n[$0 + 3], n[$0 + 4], n[$0 + 5]), c: V3(n[$0 + 6], n[$0 + 7], n[$0 + 8])) }
    }

    private static func firstError(_ text: String) -> String {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.firstIndex { $0.contains("*ERROR") }.map { lines[$0...].prefix(2).joined(separator: " ") } ?? "it stopped early"
    }

    @discardableResult private func start(_ program: String, _ arguments: [String]) throws -> String {
        let process = Process(), log = folder.appendingPathComponent("log.txt")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        let output = try FileHandle(forWritingTo: log)
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        // pip's gmsh is a script that looks for the python beside it
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = URL(fileURLWithPath: program).deletingLastPathComponent().path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        environment["OMP_NUM_THREADS"] = "\(simulationThreads)"
        process.environment = environment
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, output, output)
        try lock.withLock {
            if stopped { throw SimulationError("Stopped") }
            try process.run()
            running = process
        }
        process.waitUntilExit()
        try lock.withLock {
            running = nil
            if stopped { throw SimulationError("Stopped") }
        }
        return (try? String(contentsOf: log, encoding: .utf8)) ?? ""
    }
}
