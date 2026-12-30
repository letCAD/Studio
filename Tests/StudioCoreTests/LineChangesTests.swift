import Testing
@testable import StudioCore

// a change of several lines, taken apart so that each can go back alone
@Suite struct LineChangesTests {
    private func old(_ before: [String], _ now: [String]) -> [[String]] {
        let lines = GitHunk(at: 5, count: now.count, old: before).byLine(now)
        #expect(lines.flatMap(\.old) == before)  // nothing is lost, and all of them together are the whole change
        #expect(lines.map(\.at) == Array(5..<5 + now.count) && lines.allSatisfy { $0.count == 1 })
        return lines.map(\.old)
    }

    @Test func aChangedLineIsFoundAmongNewOnes() {
        #expect(old(["    let lip = 2"], ["    let screws = 4", "    let lip = 3", "}"]) == [[], ["    let lip = 2"], []])
    }

    @Test func linesChangedTogetherGoBackAlone() {
        #expect(old(["var a = 1", "var b = 2"], ["var a = 3", "var b = 4"]) == [["var a = 1"], ["var b = 2"]])
    }

    @Test func aRewrittenLineTakesThePlaceOfTheOldOne() {
        #expect(old(["Cylinder(4)"], ["Box(1, 2, 3)", ".fillet(2)"]) == [["Cylinder(4)"], []])
    }

    @Test func aDeletedLineComesBackWithTheOneBesideIt() {
        #expect(old(["gone", "var side = 30"], ["var side = 34", "new"]) == [["gone", "var side = 30"], []])
        #expect(old(["var side = 30", "gone", "too"], ["var side = 34", "var side = 35"]).map(\.count) == [1, 2])
    }

    @Test func newLinesAndDeletedLines() {
        #expect(old([], ["a", "", "b"]) == [[], [], []])
        let deleted = GitHunk(at: 3, count: 0, old: ["a", "b"])
        #expect(deleted.byLine([]) == [deleted])
    }
}
