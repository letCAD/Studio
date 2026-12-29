import Foundation

// what the server is doing to the model
enum BuildStage: String, Encodable {
    case code, draft, exact
    case check  // the exact model again, with the exact clash check
}

// a step of the build under way, for the loader
struct BuildStep: Encodable {
    enum State: String, Encodable { case done, active, pending }
    let key, label: String
    var state = State.pending
    var done = 0, total = 0  // of the active step, when it has a count
    var elapsed: Double?
    var expected: Double?  // how long it took last time

    // compiling, then the builder's steps as its log tells them. timings: those of the last build, by stage
    static func list(_ stage: BuildStage, compile: Compiler.Progress, log: URL?, timings: [BuildStage: [String: Double]], requirements: Bool) -> [BuildStep] {
        let at = stage == .code ? nil : log.flatMap(Marker.init)
        let names = names(exact: stage == .exact || stage == .check, requirements: requirements)
        let current = stage == .code ? -1 : names.firstIndex { $0.0 == at?.key } ?? 0
        let steps = names.enumerated().map { i, name in
            var step = BuildStep(key: name.0, label: name.1, expected: timings[stage == .code ? .draft : stage]?[name.0])
            if i < current { step.state = .done }
            if i == current {
                step.state = .active
                (step.done, step.total) = (at?.done ?? 0, at?.total ?? 0)
                step.elapsed = at.map { Date().timeIntervalSince1970 - $0.since }
            }
            return step
        }
        return (stage == .code ? [compiling(compile)] : []) + steps
    }

    private static func names(exact: Bool, requirements: Bool) -> [(String, String)] {
        let both = [("shapes", "Building shapes in OpenCascade"), ("mesh", "Meshing parts"), ("references", "Meshing reference parts")]
        guard exact else { return both }
        return both + [("3mf", "Writing the 3MF files"), ("assembly", "Writing the assembly STEP"), ("checks", "Checking for clashes")]
            + (requirements ? [("requirements", "Checking requirements")] : [])
    }

    private static func compiling(_ progress: Compiler.Progress) -> BuildStep {
        var step = BuildStep(key: "compile", label: "Compiling Swift", state: .active)
        if let log = progress.log, let text = try? String(contentsOf: log, encoding: .utf8), let count = text.matches(of: /\[(\d+)\/(\d+)\]/).last {
            (step.done, step.total) = (Int(count.1) ?? 0, Int(count.2) ?? 0)
        }
        (step.elapsed, step.expected) = (Date().timeIntervalSince(progress.started), progress.seconds)
        return step
    }

    // the last PROGRESS line of a builder's log: the step, how far it is and since when
    private struct Marker {
        let key: String
        let done, total: Int
        let since: Double

        init?(_ log: URL) {
            guard let text = try? String(contentsOf: log, encoding: .utf8), let line = text.split(separator: "\n").last(where: { $0.hasPrefix("PROGRESS\t") })
            else { return nil }
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count == 5 else { return nil }
            (key, done, total, since) = (fields[1], Int(fields[2]) ?? 0, Int(fields[3]) ?? 0, Double(fields[4]) ?? 0)
        }
    }
}
