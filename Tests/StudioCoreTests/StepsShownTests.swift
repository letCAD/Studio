import Testing
@testable import StudioCore

// what the Mac app says of a part that is stepped back, has steps off, or one moved
struct StepsShownTests {
    private func part(_ body: String) throws -> CodeSteps.Part {
        let texts = ["Bin.swift": "struct Bin: Solid {\n    var body: some Solid {\n        \(body)\n    }\n}\n"]
        return CodeSteps.Part(label: "Bin", owner: "Bin", file: "Bin.swift", steps: try #require(StepBack.steps("Bin", in: texts)), back: true)
    }

    @Test func theBarSaysWhere() throws {
        let bin = try part("Box(20).fillet(2).hollow(wall: 1).chamfer(1)")
        #expect(StepsShown(bin, step: 1, off: []).line == "after Round, step 2 of 4")
        #expect(StepsShown(bin, step: 3, off: [1]).line == "without Round")
        #expect(StepsShown(bin, step: 2, off: [1, 3]).line == "after Hollow, step 3 of 4, without Round and Chamfer")
        #expect(StepsShown(bin, step: 3, off: [1, 2, 3]).line == "without 3 steps")
        #expect(StepsShown(bin, step: 3, off: []).line == "as it is in the code now")
        let kept = try part("Box(20)/* off: .fillet(2) */.hollow(wall: 1)")
        #expect(kept.off == [1])
        #expect(!StepsShown(kept, step: 2, off: [1]).isTurned)
        #expect(StepsShown(kept, step: 2, off: [2]).line == "without Hollow and with Round")
        #expect(StepsShown(bin, step: 3, off: [], move: .init(from: 1, to: 2)).line == "Round after Hollow, not in your code yet")
        #expect(StepsShown(bin, step: 3, off: [], move: .init(from: 3, to: 1)).line == "Chamfer before Round, not in your code yet")
        #expect(StepsShown(bin, step: 3, off: [], move: .init(from: 3, to: 1)).order == [0, 3, 1, 2])
    }

    @Test func itFindsTheStepThatBrokeIt() async throws {
        let bin = try part("Box(20).fillet(2).hollow(wall: 1).chamfer(1)"), bad = "Rounding 2.0 mm failed. Use less"
        let later = StepsShown(bin, step: 3, off: [])
        var found = await later.broke([bad], failed: false) { step, _ in .init(problems: step >= 1 ? [bad] : [], error: nil) }
        #expect(found?.step == 1)
        #expect(later.words(of: try #require(found)) == "Step 2, Round, broke it: Rounding 2.0 mm failed")
        found = await later.broke([bad], failed: true) { _, _ in .init(problems: [], error: nil) }
        #expect(later.words(of: try #require(found)) == "This step broke it: Rounding 2.0 mm failed")

        let without = StepsShown(bin, step: 3, off: [1])
        found = await without.broke([bad], failed: false) { step, asWritten in .init(problems: !asWritten && step == 2 ? [bad] : [], error: nil) }
        #expect(without.words(of: try #require(found)) == "Without it, step 3, Hollow, can't be made: Rounding 2.0 mm failed")

        let moved = StepsShown(bin, step: 3, off: [], move: .init(from: 1, to: 2))
        found = await moved.broke([bad], failed: true) { step, _ in .init(problems: [], error: step == 2 ? bad : nil) }
        #expect(moved.words(of: try #require(found)) == "Round can't be made there: Rounding 2.0 mm failed")
        found = await moved.broke([bad], failed: true) { _, _ in .init(problems: [], error: bad) }
        #expect(moved.words(of: try #require(found)) == "The part can't be made in this order: Rounding 2.0 mm failed")
        found = await moved.broke([bad], failed: true) { _, _ in nil }
        #expect(found == nil)
    }

    @Test func whereARowIsDropped() {
        let heights = [24.0, 24, 72, 24]  // the third is unfolded
        #expect(StepsShown.place(100, 1, heights: heights, within: [1, 3]) == 2)
        #expect(StepsShown.place(140, 1, heights: heights, within: [1, 3]) == 3)
        #expect(StepsShown.place(500, 1, heights: heights, within: [1, 2]) == 2)
        #expect(StepsShown.place(-50, 3, heights: heights, within: [1, 3]) == 1)
        #expect(StepsShown.place(30, 1, heights: heights, within: [1, 3]) == 1)
    }

    @Test func numbersAreNotOtherSteps() {
        let code = StepsShown.withoutNumbers("Box(20.5).fillet(2, on: true).color(\"#ff2600\")")
        #expect(code == StepsShown.withoutNumbers("Box(8).fillet(12, on: false).color(\"#00ff00\")"))
        #expect(code != StepsShown.withoutNumbers("Box(20.5).chamfer(2, on: true).color(\"#ff2600\")"))
    }

    @Test func sameShape() {
        let a: [SIMD3<Float>] = [[0, 0, 0], [10, 0, 0], [0, 10, 0], [0, 0, 5], [10, 0, 5], [0, 10, 5]]
        #expect(StepsShown.isSame(a, Array(a[3...]) + Array(a[..<3])))
        #expect(!StepsShown.isSame(a, a.map { $0 + [0, 0, 1] }))
        #expect(!StepsShown.isSame(a, Array(a[..<3])))
    }
}
