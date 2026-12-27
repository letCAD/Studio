import Foundation
import Testing
@testable import Code2CADCore

@Suite struct TouchedPartsTests {
    private let still = "1,0,0,0,0,1,0,0,0,0,1,0"

    private func preview(_ parts: [(name: String, size: Int, place: String?)], opaque: Bool = false, issues: [String] = []) -> String {
        let nodes = parts.map { part in
            let box = #"{"op":"\#(opaque ? "opaque" : "box")","size":[\#(part.size),2,3]}"#
            return #"{"name":"\#(part.name)","ghost":false,"opaque":\#(opaque),"node":\#(part.place.map { #"{"op":"place","m":[\#($0)],"child":\#(box)}"# } ?? box)}"#
        }
        return #"{"parts":[\#(nodes.joined(separator: ","))],"issues":[\#(issues.map { "\"\($0)\"" }.joined(separator: ","))]}"#
    }

    @Test func onlyThePartsWithAnotherTreeAreBuilt() throws {
        let touched = try #require(TouchedParts.between(preview([("lid", 4, nil), ("cup", 5, nil)]), preview([("lid", 4, nil), ("cup", 6, nil)])))
        #expect(touched.others == ["cup"] && touched.moved.isEmpty)
        #expect(touched.of(["lid"]).names.isEmpty)
    }

    @Test func aPartElsewhereIsMoved() throws {
        // a quarter turn about Z and 10 up, from 5 along X
        let from = "1,0,0,5,0,1,0,0,0,0,1,0", to = "0,-1,0,0,1,0,0,0,0,0,1,10"
        let touched = try #require(TouchedParts.between(preview([("arm", 4, from)]), preview([("arm", 4, to)])))
        #expect(touched.others.isEmpty)
        let move = try #require(touched.moved["arm"])
        #expect(move([6, 0, 1, 5, 2, 0]) == [0, 1, 11, -2, 0, 10])
        #expect(try #require(TouchedParts.between(preview([("arm", 4, nil)]), preview([("arm", 4, to)]))).moved["arm"] != nil)
        #expect(try #require(TouchedParts.between(preview([("arm", 4, still)]), preview([("arm", 4, nil)]))).names.isEmpty)
    }

    // its triangles would face inwards
    @Test func aMirroredPartIsBuilt() throws {
        let touched = try #require(TouchedParts.between(preview([("arm", 4, still)]), preview([("arm", 4, "-1,0,0,0,0,1,0,0,0,0,1,0")])))
        #expect(touched.others == ["arm"] && touched.moved.isEmpty)
    }

    @Test func aPartThePreviewOnlyKnowsTheBoxOfIsBuilt() throws {
        let one = preview([("board", 4, nil)], opaque: true)
        #expect(try #require(TouchedParts.between(one, one)).others == ["board"])
    }

    @Test func aSharedSolidIsTheSameInAnotherProgram() throws {
        let one = { (id: Int) in #"{"issues":[],"parts":[{"name":"plug","opaque":false,"node":{"op":"union","children":[{"op":"once","id":"\#(id)","child":{"op":"box"}}]}}]}"# }
        #expect(try #require(TouchedParts.between(one(1), one(2))).names.isEmpty)
    }

    @Test func itCantAlwaysBeTold() {
        let one = preview([("lid", 4, nil)])
        #expect(TouchedParts.between(one, preview([("lid", 4, nil), ("cup", 5, nil)])) == nil)
        #expect(TouchedParts.between(one, #"{"error":"no"}"#) == nil)
        // a fillet the preview can't draw has another radius
        #expect(TouchedParts.between(preview([("lid", 4, nil)], issues: ["Rounding 2.0 mm"]), preview([("lid", 4, nil)], issues: ["Rounding 3.0 mm"])) == nil)
        let threaded = preview([("lid", 4, nil)], issues: ["The thread is not in the instant preview"])
        #expect(TouchedParts.between(threaded, threaded) == nil)
    }
}
