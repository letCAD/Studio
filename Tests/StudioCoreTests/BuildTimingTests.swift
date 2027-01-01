import Testing
@testable import StudioCore

@Suite struct BuildTimingTests {
    private let draft = BuildTiming.Build(started: 103, seconds: 1, steps: ["shapes": 0.6, "mesh": 0.3, "checks": 0.001])
    private let exact = BuildTiming.Build(started: 104, seconds: 2, steps: ["shapes": 0.5, "checks": 1.5])

    private func labels(_ t: BuildTiming, at now: Double) -> [String] { t.segments(at: now).map { "\($0.phase) \($0.label) \(($0.seconds * 100).rounded() / 100)" } }

    @Test func aChangeInTheCode() throws {
        var t = try #require(BuildTiming.follow(nil, building: "code", hasError: false, at: 100))
        #expect(labels(t, at: 102) == ["draft Compiling Swift… 2.0"])
        t = try #require(BuildTiming.follow(t, building: "draft", hasError: false, at: 102.9))
        #expect(labels(t, at: 103) == ["draft Draft building… 3.0"])
        t.came(.draft, draft); t.shown(.draft, draft, at: 104.2)
        #expect(t.draftShown == 104.2 && t.done == nil)
        #expect(labels(t, at: 105) == ["draft Compiling Swift 3.0", "draft shapes 0.6", "draft meshing 0.3", "draft launch, saving 0.1", "exact Exact building… 1.0"])
        t.came(.exact, exact)
        #expect(labels(t, at: 106.1).last == "exact Loading… 0.1")
        t.shown(.exact, exact, at: 106.2)
        #expect(labels(t, at: 200).suffix(3) == ["exact shapes 0.5", "exact clash checks 1.5", "exact loading into the viewer 0.2"])
        #expect(t.done == 106.2 && abs(t.segments(at: 200).reduce(0) { $0 + $1.seconds } - 6.2) < 0.001)
        #expect(BuildTiming.follow(t, building: nil, hasError: false, at: 300) == t && BuildTiming.follow(t, building: "exact", hasError: false, at: 300) == t)
        #expect(BuildTiming.follow(t, building: "draft", hasError: false, at: 300) == BuildTiming.follow(nil, building: "draft", hasError: false, at: 300))
    }

    @Test func aDraftNobodySaw() {
        var t = BuildTiming(start: 103.9)
        t.came(.exact, exact)
        #expect(labels(t, at: 106).first == "exact waiting for the builder 0.1")
    }

    @Test func aBuildThatFails() throws {
        var t = BuildTiming(start: 102)
        t.came(.draft, .init(started: 90, seconds: 1, steps: [:]))  // from before the change
        #expect(labels(t, at: 103) == ["draft Draft building… 1.0"])
        t.came(.draft, draft)
        t = try #require(BuildTiming.follow(t, building: nil, hasError: true, at: 105))
        #expect(t.hasFailed && t.done == 105 && t.segments(at: 200).allSatisfy { $0.phase == .draft })
    }
}
