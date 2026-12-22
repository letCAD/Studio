import Foundation
import Testing
@testable import Code2CAD

private struct Lid { var open = true }

// a model whose pilot is written 2 deep in the code, under a slider that starts at 3
private struct Pilot: Design {
    var depth: Double = 2
    var width: Double = 5
    var lid = Lid()
    static var parameters: [Parameter<Pilot>] { [
        .size("depth", "Cover", "Screw pilot depth", 3...10, \.depth),
        .size("width", "Cover", "Width", 4...20, \.width),
        .toggle("open", "Lid", "Open", \.lid.open),
    ] }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly { throw BuildError("not built in tests") }
}

@Suite struct SizeLimitTests {
    @Test func theCodesOwnValueIsAllowedOutsideItsSlider() throws {
        let model = try Pilot(values: ["depth": 2, "width": 5])  // every size sent, as the Mac app does
        #expect(model.depth == 2)
    }

    @Test func aSwitchIsABoolInTheModelAndANumberOutside() throws {
        let open = Pilot.parameters[2]
        #expect(open.toggle && Pilot()[keyPath: open.path] == 1)
        #expect(Pilot.place(of: open.written) == ("Lid", "open"))
        #expect(try Pilot(values: ["open": 0]).lid.open == false)
        #expect(throws: BuildError.self) { try Pilot(values: ["open": 0.5]) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{"open": false, "width": 6}"#.utf8).write(to: file)
        let read = try Pilot(overrides: file)
        #expect(read.lid.open == false && read.width == 6)
    }

    @Test func onlyASwitchChanged() {
        let on = SizeCode(["Lid.swift": "import LetCAD\nstruct Lid: Solid {\n    var open = true\n}"])
        let off = SizeCode(["Lid.swift": "import LetCAD\nstruct Lid: Solid {\n    var open = false\n}"])
        let number = SizeCode(["Lid.swift": "import LetCAD\nstruct Lid: Solid {\n    var open = 1 // toggle\n}"])
        #expect(off.differsOnlyInSizes(from: on) && off.changes(from: on) == ["open": 0])
        #expect(!number.differsOnlyInSizes(from: on))
    }

    @Test func otherValuesOutsideTheSliderAreStillRefused() {
        #expect(throws: BuildError.self) { try Pilot(values: ["depth": 1]) }
        #expect(throws: BuildError.self) { try Pilot(values: ["width": 30]) }
        #expect((try? Pilot(values: ["depth": 4]))?.depth == 4)
    }
}
