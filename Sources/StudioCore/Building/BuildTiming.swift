// What a change took until the draft, then the exact model, was on screen, step by step. Times are in seconds since 1970.
// The browser page has its own in viewer/building/timing.js
public struct BuildTiming: Sendable, Equatable {
    public enum Phase: String, Sendable { case draft, exact }
    // a build as its builder timed it
    public struct Build: Sendable, Equatable {
        let started, seconds: Double
        let steps: [String: Double]
        public init(started: Double, seconds: Double, steps: [String: Double]) { (self.started, self.seconds, self.steps) = (started, seconds, steps) }
    }
    public struct Segment: Sendable, Equatable {
        public let key, label: String
        public let seconds: Double
        public let phase: Phase
    }

    public let start: Double
    public private(set) var done, draftShown: Double?
    public private(set) var hasFailed = false
    private var exactShown: Double?
    private var stage: String?
    private var isCompiled = false
    private var builds: [Phase: Build] = [:]

    public init(start: Double) { self.start = start }

    // what the server says it is building, as often as it says it; a change made in an editor starts a new one
    public static func follow(_ timing: BuildTiming?, building: String?, hasError: Bool, at now: Double) -> BuildTiming? {
        let isNew = (timing == nil || timing?.done != nil) && (building == "code" || building == "draft")
        guard var next = isNew ? BuildTiming(start: now) : timing, next.done == nil else { return timing }
        next.stage = building
        if building == "code" { next.isCompiled = true }
        if building == nil, hasError { (next.done, next.hasFailed) = (now, true) }
        return next
    }

    // it came; not one from before this change
    public mutating func came(_ phase: Phase, _ build: Build) {
        if done == nil, build.started >= start - 1 { builds[phase] = build }
    }

    public mutating func shown(_ phase: Phase, _ build: Build, at now: Double) {
        guard done == nil, builds[phase] == build else { return }
        if phase == .draft { draftShown = now } else { (exactShown, done) = (now, now) }
    }

    public func segments(at now: Double) -> [Segment] {
        let now = done ?? now
        var all: [Segment] = [], at = start
        func add(_ key: String, _ label: String, _ seconds: Double, _ phase: Phase) { all.append(Segment(key: key, label: label, seconds: max(seconds, 0), phase: phase)) }
        // waiting for it, compiling first maybe, its steps, then the rest. A quick draft can finish between two polls, unseen
        for phase in builds[.draft] == nil && builds[.exact] != nil ? [Phase.exact] : [.draft, .exact] {
            guard let build = builds[phase] else {
                if hasFailed, phase == .exact { return all }
                let isCode = stage == "code"
                add(isCode ? "compile" : "live", isCode ? "Compiling Swift…" : phase == .draft ? "Draft building…" : "Exact building…", now - at, phase)
                return all
            }
            if build.started - at > 0.05 {
                let compiled = phase == .draft && isCompiled
                add(compiled ? "compile" : "other", compiled ? "Compiling Swift" : "waiting for the builder", build.started - at, phase)
            }
            let steps = [("shapes", "shapes"), ("mesh", "meshing"), ("references", "reference parts"), ("checks", "clash checks")]
                .compactMap { key, label in build.steps[key].map { (key, label, $0) } }.filter { $0.2 >= 0.005 }
            for (key, label, seconds) in steps { add(key, label, seconds, phase) }
            let rest = build.seconds - steps.reduce(0) { $0 + $1.2 }
            if rest >= 0.01 { add("other", "launch, saving", rest, phase) }
            at = build.started + build.seconds
        }
        if !hasFailed { add(exactShown == nil ? "live" : "load", exactShown == nil ? "Loading…" : "loading into the viewer", (exactShown ?? now) - at, .exact) }
        return all
    }
}
