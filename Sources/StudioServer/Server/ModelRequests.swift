import StudioCore
import Foundation

// the model shown, building it, and its instant preview
extension Requests {
    private struct State: Encodable {
        let building: BuildStage?
        let error: String?
        let base: String?
        let report: Report?
        let version: Int  // of what is shown and being built, for /changed
        let code: Double  // changes when a source file does
        let current: Bool  // the model shown was built from the code as it is now
        let steps: [BuildStep]?
        let focus: [String]?
        let colors: [ColorMark]  // marked in the code, painted by the page over the report's colours
        let changes: Bool  // what each size changes is known already, so it can be asked while the model is built
        let testable: Bool  // the parts' exact files are there, so a test can run
        let simulating: TestRunner.Progress?
        var tools = EdgeEdit.words + ["hole", "move", "pull", "draw"]  // the shape tools it can write, so a newer page can say to restart
        let installing: String?  // the step of installing Gmsh and CalculiX
    }

    func state(_ request: Request) -> Answer {
        builder.draftBuilt()
        builder.takeExport()
        let report = builder.report, written = code.dates.values.reduce(0) { $0 + $1.timeIntervalSince1970 }
        return .json(
            State(
                building: builder.stage, error: builder.problem, base: report == nil ? nil : builder.shown.map(Served.address), report: report,
                version: news.version,
                code: written, current: builder.shownCurrent, steps: builder.steps, focus: builder.focus?.sorted(), colors: code.latest.colors,
                changes: finder.knowsAll,
                testable: builder.exactFiles != nil, simulating: tests.progress, installing: tests.installer.step))
    }

    // answered when the state is newer than the version known, or after the seconds asked for
    func changed(_ request: Request, _ reply: @escaping Reply) {
        func number(_ name: String) -> Double? { request.query(name).flatMap(Double.init) }
        news.wait(known: number("version").flatMap(Int.init(exactly:)), seconds: min(max(number("seconds") ?? 10, 0), 30)) { reply(.done()) }
        builder.watchDraft()
    }

    func view(_ request: Request) -> Answer { .json(ModelView(builder.report, code)) }

    func fits(_ request: Request) -> Answer {
        let summary = builder.report?.clearance.map { clearance in
            let fits = clearance.fits.map {
                FitList.Fit(
                    a: $0.a, b: $0.b, kind: $0.kind, distance: $0.distance, volume: $0.volume, points: $0.points, file: $0.file, expected: $0.expected,
                    depth: $0.depth)
            }
            return FitList.summary(fits, gap: request.query("gap").flatMap(Double.init), buildGap: clearance.gap, reach: clearance.reach)
        }
        return .json(summary)
    }

    // with these sizes
    func build(_ request: Request) throws -> Answer {
        builder.buildAgain(try request.json())
        return .done()
    }

    func check(_ request: Request) throws -> Answer {
        try request.needJSON()
        builder.check()
        return .done()
    }

    private struct Focus: Decodable { let parts: [String]? }

    func focus(_ request: Request) throws -> Answer {
        builder.show(only: try request.json(Focus.self).parts.map { Set($0) })
        return .done()
    }

    // MARK: - before it's built

    func sketch(_ request: Request, _ reply: @escaping Reply) throws {
        previewer.describe(try request.json()) { reply($0.answer) }
    }

    private struct Changes: Encodable {
        // rates: mm each triangle of the file goes outwards when the size is one more
        struct Part: Encodable {
            let name: String
            let moves: Bool
            let file: String
            let rates: [Double?]
        }
        let parts: [Part]
    }

    // what a size changes, then the sizes that are asked about after it. Answers when both drafts are built
    func nudge(_ request: Request, _ reply: @escaping Reply) throws {
        let keys: [String] = try request.json(), previews = builder.previews
        guard let key = keys.first else { throw Request.bad }
        finder.find(key, next: Array(keys.dropFirst())) { found in
            DispatchQueue.global(qos: .userInitiated).async { reply(found.map { Self.changes($0, into: previews) }.answer) }
        }
    }

    // as STL files beside the drafts, for the page to load
    private static func changes(_ found: [ChangedPart], into previews: URL) -> Changes {
        let folder = previews.appendingPathComponent("changes-\(UUID().uuidString.prefix(8))")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let written = found.enumerated().compactMap { n, change -> Changes.Part? in
            let name = "change-\(n).stl"
            guard (try? STL.write(change.positions).write(to: folder.appendingPathComponent(name))) != nil else { return nil }
            return .init(name: change.name, moves: change.moves, file: Served.address(of: folder) + name, rates: change.rates)
        }
        return Changes(parts: written)
    }
}
