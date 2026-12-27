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
    private let progress: (String) -> Void, tell: (SimulationResult) -> Void
    private let lock = NSLock()
    private var running: Process?
    private var stopped = false

    // tell: called with each answer that a closer one follows
    public init(_ folder: URL, tools: SimulationTools, progress: @escaping (String) -> Void, tell: @escaping (SimulationResult) -> Void = { _ in }) throws {
        (self.folder, self.tools, self.progress, self.tell) = (folder, tools, progress, tell)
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
            result.bare = (error as? SimulationError)?.bare
        }
        result.seconds = Date().timeIntervalSince(start)
        return result
    }

    // a part's mesh, and the part itself
    private struct Part {
        let step: String, shape: [Triangle], box: Box3, volume: Double
        let thickness: Double

        init(step: String, stl: String) {
            (self.step, shape) = (step, SimulationRun.triangles(stl))
            box = Box3(shape.flatMap { [$0.a, $0.b, $0.c] })
            volume = abs(shape.reduce(0.0) { $0 + $1.a.dot($1.b.cross($1.c)) }) / 6
            thickness = SimulationProblem.thickness(volume: volume, area: shape.reduce(0.0) { $0 + $1.across.length } / 2)
        }
        // tetrahedra about as big as the part is thick
        var size: Double { min(box.size.length / 10, max(box.size.length / 60, 1.2 * thickness)) }
    }

    private static func count(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "en_US"))) }

    private func solve() throws -> SimulationResult {
        guard tools.ready else { throw SimulationError("Gmsh and CalculiX aren't both installed") }
        for m in [job.material] + job.others.compactMap(\.material) {
            guard m.stiffness > 0, m.strength ?? 1 > 0, (0..<0.5).contains(m.poisson) else { throw SimulationError("The figures of \(m.name) can't be right") }
        }
        let part = Part(step: job.step, stl: job.stl), test = job.test
        guard !part.shape.isEmpty else { throw SimulationError("The part has no mesh to measure") }
        var size = part.size
        let spots: [Spot] = (test.held + test.presses.flatMap { [$0.at, $0.opposite].compactMap { $0 } }).compactMap { place in
            place.radius.flatMap { r in place.isWhole && r > 0 ? (point: Box3(place.box).moved(V3(place.point), to: part.box), radius: r, fine: r / 2.5) : nil }
        }

        // threads and slivers can make a mesh cross itself, which a finer one doesn't
        var last: Error = SimulationError("Gmsh couldn't make a mesh of the part")
        for attempt in 1...4 {
            defer { size /= 1.5 }
            do {
                progress(attempt == 1 ? "Making the mesh" : "Making a finer mesh, try \(attempt)")
                let start = Date()
                let (mesh, used) = try tested(part, size: size, spots: spots)
                var answer = try solve(mesh, part, size: used, spots, after: nil)
                answer.took = Date().timeIntervalSince(start)
                return try refined(answer, part, spots)
            } catch let error as SimulationError where !error.unclear.isEmpty || !error.bare.isEmpty || isStopped {
                throw error
            } catch { last = error }
            // what a finer mesh can't help
            if let e = last as? SimulationError, !(e.description.hasPrefix("Gmsh") || e.description.hasPrefix("CalculiX")) { throw e }
        }
        throw last
    }

    private typealias Spot = (point: V3, radius: Double, fine: Double)

    // an answer, and what the next one starts from
    private struct Answer {
        var result: SimulationResult
        var group: SimulationGroup
        var moves: [V3]  // of all points of the group
        var closed: [Bool] = []  // the links that push
        var meshes: [String: SimulationMesh] = [:]  // for the next one, of the parts that hold it up
        var away: Set<String> = []  // parts that were only pushed away
        var took = 0.0  // seconds, for the first
    }

    // One answer for one mesh of the tested part. With one before it, what holds it up is known, and nearly where
    private func solve(_ mesh: SimulationMesh, _ part: Part, size: Double, _ spots: [Spot], after before: Answer?) throws -> Answer {
        let test = job.test, problem = try SimulationProblem(mesh, test: test, material: job.material, box: part.box)
        try fits(mesh.elements.count)
        let group = SimulationGroup(problem, SimulationBody(name: test.part, mesh: mesh, material: job.material, shape: TriangleGrid(part.shape)), size: size)
        if let before, before.group.bodies.count > 1 { return try supported(group, nil, before.result, spots, after: before) }
        progress("Solving \(Self.count(mesh.elements.count)) pieces")
        let alone = try problem.read(answer(to: problem.input()))
        let shapes = job.others.filter { $0.name == test.clear }.reduce(into: [:]) { $0[$1.name] = Self.triangles($1.stl) }
        return try supported(group, alone, problem.result(alone, test: test, others: shapes), spots, after: before)
    }

    // Closer answers, with finer meshes where the stress changes most, until one hardly differs from the one before
    private func refined(_ first: Answer, _ part: Part, _ spots: [Spot]) throws -> SimulationResult {
        let start = Date()
        var answer = first, seconds = first.took, changes: [(moves: Double, stress: Double)] = []
        show()
        func show() { answer.result.seconds = Date().timeIntervalSince(start) + first.took; tell(answer.result) }
        func done(_ settled: Bool, _ note: String? = nil) -> SimulationResult {
            answer.result.settled = settled
            if let note { answer.result.notes.append(note) }
            return answer.result
        }
        while true {
            let pieces = Double(answer.result.elements), used = Date().timeIntervalSince(start) + first.took
            // how many more there is memory and time for; it takes a bit longer than in step with them
            let time = pieces * pow(max(0, Self.patience - used) / seconds, 1 / 1.6)
            let count = min(pieces * 2.5, 0.9 * Self.room, time)
            guard count > 1.3 * pieces else {
                return done(false, time < 0.9 * Self.room ? "A closer answer would take several minutes" : "A closer answer needs more memory than this computer has free")
            }
            let next: Answer
            let began = Date()
            do {
                progress("Making the mesh finer where the stress changes")
                next = try closer(answer, part, spots, count: count)
            } catch {
                if isStopped { return done(false) }
                return done(false, "A finer mesh couldn't be made or solved")
            }
            seconds = Date().timeIntervalSince(began)
            let before = answer.result
            func change(_ a: Double?, _ b: Double?) -> Double { a.flatMap { a in b.map { abs($0 - a) / max(abs($0), 1e-12) } } ?? 0 }
            changes.append((max(change(before.most?.value, next.result.most?.value), change(before.squeeze, next.result.squeeze)), change(before.worst?.value, next.result.worst?.value)))
            answer = next
            answer.result.step = before.step + 1
            let last = changes.last!, enough = Self.enough
            answer.result.change = max(last.moves, last.stress)
            if max(last.moves, last.stress) <= enough { return done(true) }
            // the movement is known, and the stress goes on rising where two faces meet
            if changes.count > 1, last.moves <= enough, let worst = answer.result.worst, worst.value > before.worst?.value ?? 0 {
                let mesh = answer.group.bodies[0].mesh
                if mesh.isInsideCorner(V3(worst.point), within: max(0.3, answer.group.size / 4)) {
                    answer.result.corner = worst.point
                    answer.result.change = last.moves
                    return done(true, "The highest stress is in a sharp inside corner, at the white dot under Stress. There it has no end: the finer the mesh, the higher it gets. Round that corner to see what the part really takes")
                }
            }
            show()
        }
    }

    private static let enough = 0.05, patience = 180.0  // seconds in all

    // the same with meshes that fit the last answer better
    private func closer(_ answer: Answer, _ part: Part, _ spots: [Spot], count: Double) throws -> Answer {
        let bodies = answer.group.bodies
        let parts = bodies.map { body in
            (mesh: body.mesh, errors: SimulationErrors(body.mesh, answer.moves[body.start..<body.start + body.mesh.points.count], body.material), least: answer.group.size / 20, most: body.size)
        }
        let sizes = SimulationMesh.sizes(parts, count: count)
        var before = answer, main: SimulationMesh?
        for (i, body) in bodies.enumerated() {
            try body.mesh.sizeView(sizes[i]).write(to: folder.appendingPathComponent("size.pos"), atomically: true, encoding: .utf8)
            let own = i == 0 ? part : job.others.first { $0.name == body.name }.map { Part(step: $0.step, stl: $0.stl) }!
            let made = try mesh(own, i == 0 ? "part" : "other", size: body.size, view: "size.pos", spots: i == 0 ? spots : [])
            if i == 0 { main = made } else { before.meshes[body.name] = made }
        }
        return try solve(main!, part, size: answer.group.size, spots, after: before)
    }

    // The same with the parts it bends into holding it up, and the ones those are pushed into.
    // alone: by itself; none when the answer before says what holds it up. first: the result that goes with it
    private func supported(_ group: SimulationGroup, _ alone: (moves: [V3], stress: [Double])?, _ first: SimulationResult, _ spots: [Spot], after before: Answer?) throws -> Answer {
        let test = job.test, problem = group.main
        let nothing = [V3](repeating: .zero, count: group.count)
        var group = group, solved = alone ?? (nothing, nothing.map { _ in 0 }), left: [String: TriangleGrid] = [:], notes: [String] = []
        var away = before?.away ?? [], known = alone == nil ? before : nil
        if problem.balanced { solved.moves = problem.withoutDrift(solved.moves) }
        for name in away.sorted() { notes.append(Self.pushedAway(name)) }
        for other in job.others where test.supports?[other.name] != .out && !away.contains(other.name) { left[other.name] = TriangleGrid(Self.triangles(other.stl)) }
        let most = first.most?.value ?? 0
        var closed: [Bool] = [], depth: [Double] = []

        // glued parts hold from the start, wherever they touch it
        var wanted = Set(left.keys.filter { test.supports?[$0] == .glued }).union(known.map { $0.group.bodies.dropFirst().map(\.name) } ?? Array(group.reached(left, solved.moves)))
        while !wanted.isEmpty {
            // the part it must stay clear of can do without a material: that it is reached is the answer already
            let bare = job.others.filter { wanted.contains($0.name) && $0.material == nil }.map(\.name)
            for name in bare where name == test.clear { left[name] = nil; wanted.remove(name) }
            guard bare.allSatisfy({ $0 == test.clear }) else {
                let names = bare.filter { $0 != test.clear }.map { $0.replacingOccurrences(of: "_", with: " ") }
                throw SimulationError("It bends into the \(names.joined(separator: " and the ")), and what \(names.count > 1 ? "they are" : "that is") made of isn't said", bare: bare.filter { $0 != test.clear })
            }
            for other in job.others where wanted.contains(other.name) {
                left[other.name] = nil
                progress("Making the mesh of the \(other.name.replacingOccurrences(of: "_", with: " "))")
                let part = Part(step: other.step, stl: other.stl)
                // coarser than the tested part, but as fine where that is pressed: only how much it gives counts, not its small shapes
                var size = min(part.size, max(3 * group.size, part.box.size.length / 40)), made = before?.meshes[other.name]
                if made != nil, let same = before?.group.bodies.first(where: { $0.name == other.name }) { size = same.size }
                for attempt in 1...4 where made == nil {
                    do { made = try mesh(part, "other", size: size, around: 16, spots: spots.map { ($0.point, $0.radius, min(size, group.size)) }) } catch {
                        if attempt == 4 || isStopped { throw isStopped ? error : SimulationError("No mesh could be made of the \(other.name). Leave it out") }
                        size /= 1.5
                    }
                }
                group.add(SimulationBody(name: other.name, mesh: made!, material: other.material!, shape: TriangleGrid(part.shape), glued: test.supports?[other.name] == .glued, size: size), reach: max(2 * most, 5))
            }
            try fits(group.bodies.reduce(0) { $0 + $1.mesh.elements.count })
            solved.moves += [V3](repeating: .zero, count: group.count - solved.moves.count)
            depth = group.links.map { $0.depth(solved.moves) }
            // Where they are pushed together most. The rest closes by itself in a round or two, while letting go of too much
            // goes only a row of pieces at a time
            let deep = depth.max() ?? 0
            closed = group.links.indices.map { group.links[$0].glued || depth[$0] > max(0, deep / 2) }
            // or where they were with the mesh before
            if let known { closed = group.closed(like: known.group, known.closed) }
            known = nil

            var settled = false, at: (depth: [Double], push: [Double])?
            for round in 1...20 where !settled {
                progress("Solving \(Self.count(group.bodies.reduce(0) { $0 + $1.mesh.elements.count })) pieces\(group.links.contains { !$0.glued } ? ", round \(round)" : "")")
                solved = try SimulationProblem.read(answer(to: group.input(closed: closed)), points: group.count)
                let now = group.links.map { $0.depth(solved.moves) }
                let moved = problem.mesh.order.reduce(0) { max($0, solved.moves[$1].length) }
                settled = group.settle(now, closed, most: moved).settled
                if settled { break }
                var next = (depth: now, push: now.indices.map { closed[$0] ? group.links[$0].stiffness * now[$0] : 0 })
                if let at {
                    let t = group.step(from: at, to: next)
                    next = (zip(at.depth, next.depth).map { $0 + t * ($1 - $0) }, zip(at.push, next.push).map { $0 + t * ($1 - $0) })
                }
                closed = group.settle(next.depth, closed, most: moved).closed
                at = next
            }
            // one with nothing behind it is only pushed away
            if let lost = group.bodies.indices.dropFirst().first(where: { group.adrift($0, solved.moves) > 0.05 * group.load }) {
                let name = group.bodies[lost].name
                notes.append(Self.pushedAway(name))
                away.insert(name)
                group.remove(name)
                solved = try alone ?? problem.read(answer(to: problem.input()))
                if problem.balanced { solved.moves = problem.withoutDrift(solved.moves) }
                wanted = group.bodies.count > 1 ? [] : group.reached(left, solved.moves)
                if group.bodies.count > 1 {  // the others again, without it
                    let again = Set(group.bodies.dropFirst().map(\.name))
                    for name in again { group.remove(name); left[name] = TriangleGrid(Self.triangles(job.others.first { $0.name == name }!.stl)) }
                    wanted = again
                }
                continue
            }
            if !settled { notes.append("Where the parts touch didn't settle fully, so take these figures as rough") }
            wanted = group.reached(left, solved.moves)
        }
        guard group.bodies.count > 1 else {
            var result = first
            result.notes += notes
            return Answer(result: result, group: group, moves: solved.moves, away: away)
        }

        let places = group.bodies.flatMap(\.mesh.points)
        var result = problem.result((Array(solved.moves.prefix(problem.mesh.points.count)), Array(solved.stress.prefix(problem.mesh.points.count))), test: test, room: first.room)
        result.elements = group.bodies.reduce(0) { $0 + $1.mesh.elements.count }
        let moves = problem.balanced ? problem.withoutDrift(solved.moves, places: places) : solved.moves
        for i in group.bodies.indices.dropFirst() {
            var support = group.support(i, moves, solved.stress, closed: closed)
            support.strength = group.bodies[i].material.strength
            if let most = support.strength, let worst = support.worst, worst.value > most {
                notes.append("The stress in the \(support.part.replacingOccurrences(of: "_", with: " ")) is over the \(Int(most)) MPa its material takes")
                if result.passed == true { result.passed = nil }
            }
            result.supports.append(support)
        }
        for (name, deep) in group.overlap.sorted(by: { $0.key < $1.key }) {
            notes.append("The \(name.replacingOccurrences(of: "_", with: " ")) is drawn up to \(String(format: "%.1f", deep)) mm into what is beside it, which was taken as just touching")
        }
        result.notes += notes
        return Answer(result: result, group: group, moves: solved.moves, closed: closed, away: away)
    }

    private static func pushedAway(_ name: String) -> String {
        "The \(name.replacingOccurrences(of: "_", with: " ")) is pushed away, as nothing is behind it, so it was left out"
    }

    // The tested part's first mesh, quick to solve: it gets finer where that matters afterwards. And the size of its pieces
    private func tested(_ part: Part, size: Double, spots: [Spot]) throws -> (SimulationMesh, Double) {
        // round shapes that this makes too flat need a few pieces more
        var made = try unlessStopped { try mesh(part, "part", size: size, spots: spots) } ?? mesh(part, "part", size: size, around: 12, spots: spots), used = size
        for more in [1.5, 2.25] where made.elements.count > Self.many {
            if let lighter = try unlessStopped({ try mesh(part, "part", size: size * more, spots: spots) }), lighter.elements.count < made.elements.count { (made, used) = (lighter, size * more) }
        }
        return (made, used)
    }

    private func mesh(_ part: Part, _ name: String, size: Double, around: Int = 0, view: String? = nil, spots: [Spot]) throws -> SimulationMesh {
        try gmshScript(step: part.step, size: size, around: around, view: view, spots: spots).write(to: folder.appendingPathComponent("\(name).geo"), atomically: true, encoding: .utf8)
        let file = folder.appendingPathComponent("\(name).msh")
        try? FileManager.default.removeItem(at: file)
        try start(tools.gmsh!, ["\(name).geo", "-3", "-format", "msh22", "-o", "\(name).msh"])
        guard let data = try? Data(contentsOf: file) else { throw SimulationError("Gmsh couldn't make a mesh of the part") }
        let mesh = try SimulationMesh(data)
        guard abs(mesh.volume - part.volume) < 0.05 * part.volume else { throw SimulationError("Gmsh's mesh doesn't fill the part") }
        return mesh
    }

    private func fits(_ elements: Int) throws {
        guard Double(elements) < Self.room else { throw SimulationError("This needs \(Self.count(elements)) pieces, too many for this computer's memory") }
    }

    private func answer(to input: String) throws -> Data {
        try input.write(to: folder.appendingPathComponent("part.inp"), atomically: true, encoding: .utf8)
        let answer = folder.appendingPathComponent("part.frd")
        try? FileManager.default.removeItem(at: answer)
        let said = try start(tools.ccx!, ["part"])
        guard !said.contains("*ERROR"), let data = try? Data(contentsOf: answer) else { throw SimulationError("CalculiX couldn't solve it: \(Self.firstError(said))") }
        return data
    }

    // bytes CalculiX takes, from one run: 4.3 GB for 90,000 pieces, and growing faster than they do
    static func memory(for elements: Int) -> Double { 4.3e9 * pow(Double(elements) / 90_000, 1.35) }

    // as many pieces as half the computer's memory takes
    private static let room = 90_000 * pow(Double(ProcessInfo.processInfo.physicalMemory) / 2 / 4.3e9, 1 / 1.35)

    // more than this is no quick first answer
    private static let many = 60_000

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
