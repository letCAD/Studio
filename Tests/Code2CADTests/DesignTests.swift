import Testing
@testable import Code2CAD

// a model whose pilot is written 2 deep in the code, under a slider that starts at 3
private struct Pilot: Design {
    var depth: Double = 2
    var width: Double = 5
    static var parameters: [Parameter<Pilot>] { [
        .size("depth", "Cover", "Screw pilot depth", 3...10, \.depth),
        .size("width", "Cover", "Width", 4...20, \.width),
    ] }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly { throw BuildError("not built in tests") }
}

@Suite struct SizeLimitTests {
    @Test func theCodesOwnValueIsAllowedOutsideItsSlider() throws {
        let model = try Pilot(values: ["depth": 2, "width": 5])  // every size sent, as the Mac app does
        #expect(model.depth == 2)
    }

    @Test func otherValuesOutsideTheSliderAreStillRefused() {
        #expect(throws: BuildError.self) { try Pilot(values: ["depth": 1]) }
        #expect(throws: BuildError.self) { try Pilot(values: ["width": 30]) }
        #expect((try? Pilot(values: ["depth": 4]))?.depth == 4)
    }
}
