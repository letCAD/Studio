import Testing
@testable import Code2CADCore

@Suite struct UnsolvedSketchesTests {
    private let wrong = "left length = 30 can't hold together with the rules before it"

    @Test func aSketchThatCantBeMadeIsAProblem() {
        let preview = #"{"version":1,"parts":[],"sketches":[{"solved":false,"ways":0,"notes":["\#(wrong)"]},{"solved":true,"ways":1,"notes":["Not fully decided, 1 more rule for: top length"]}]}"#
        let sorted = UnsolvedSketches(preview: preview).sort(["Outline: \(wrong)", "Outline: Not fully decided, 1 more rule for: top length", "Chamfering 1 mm reduced to 0.5 mm"])
        #expect(sorted.problems == ["Outline: \(wrong)"])
        #expect(sorted.notes == ["Outline: Not fully decided, 1 more rule for: top length", "Chamfering 1 mm reduced to 0.5 mm"])
    }

    @Test func aLoftSaysAllOfItsSketchAtOnce() {
        let preview = #"{"sketches":[{"solved":false,"notes":["Decided more than once, remove one: a horizontal","b goes backwards: its length came out as -3"]}]}"#
        let note = "Outline: Decided more than once, remove one: a horizontal; Outline: b goes backwards: its length came out as -3"
        #expect(UnsolvedSketches(preview: preview).sort([note]).problems == [note])
    }

    @Test func withoutSketchesNotesStayNotes() {
        for preview in [nil, "", #"{"parts":[]}"#, #"{"sketches":[{"solved":true,"notes":[]}]}"#] {
            #expect(UnsolvedSketches(preview: preview).sort(["Outline: \(wrong)"]).problems.isEmpty)
        }
    }
}
