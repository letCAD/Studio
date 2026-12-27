import Foundation
import Testing
@testable import Code2CADCore

@Suite struct LibraryCodeTests {
    private let library = [
        (file: "Connectors.swift", text: """
            public enum USBC {
                public static let width = 9.0
                /// The socket
                public static func receptacle(depth: Double = 7) -> Extruded { }
            }
            public struct JST: Sendable {
                public var header: Box { Box(1) }
            }
            """),
        (file: "Nuts.swift", text: """
            import LetCAD
            public struct HexNutTrap: Solid {}
            public struct HexNut: Solid {
                public var body: some Solid { Box(1) }
            }
            """),
    ]
    private let model = """
        struct Bought: Assembly {
            var body: some Assembly {
                let ph = JST(.ph, pins: 2), xh = JST(.xh, pins: 2)
                HexNut(.m6)
                    .part("hex nut")
                xh.header
                    .offset(x: 20)
                    .part("JST XH header")
                USBC.receptacle().part("USB-C")
                Box(20)
                    .part("panel")
            }
        }
        """

    private func find(_ part: String, owner: String? = nil, model: String? = nil) -> LibraryCode? {
        LibraryCode.find(part, owner: owner, model: [model ?? self.model], library: library)
    }

    @Test func aPartsStruct() throws {
        let nut = try #require(find("hex nut", owner: "HexNut"))
        #expect(nut.name == "HexNut" && nut.file == "Nuts.swift" && nut.line == 2)
        #expect(nut.text == library[1].text)
    }

    @Test func whatATypeMakes() throws {
        let header = try #require(find("JST XH header", owner: "")), usb = try #require(find("USB-C"))
        #expect(header.name == "JST.header" && header.line == 6)
        #expect(usb.name == "USBC.receptacle" && usb.line == 3)
    }

    @Test func notForTheModelsOwnCode() {
        #expect(find("panel") == nil)
        #expect(find("bought", owner: "Bought") == nil)
        #expect(find("unknown") == nil)
        #expect(find("hex nut", owner: "HexNut", model: "struct HexNut: Solid {}") == nil)
    }
}
