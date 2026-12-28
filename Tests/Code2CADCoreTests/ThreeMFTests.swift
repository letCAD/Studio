import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Testing
@testable import Code2CADCore

@Suite struct ThreeMFTests {
    // a box as an STL has it: 12 triangles, each with corners of its own
    private func box(_ low: SIMD3<Float>, _ size: SIMD3<Float>) -> [Float] {
        let faces: [[Int]] = [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]]
        func corner(_ i: Int) -> [Float] { [low.x + (i & 1 == 1 ? size.x : 0), low.y + (i & 2 == 2 ? size.y : 0), low.z + (i & 4 == 4 ? size.z : 0)] }
        return faces.flatMap { f in [f[0], f[1], f[2], f[0], f[2], f[3]].flatMap(corner) }
    }

    @Test func cornersAreSharedAndSliversLeftOut() {
        let sliver: [Float] = [0, 0, 0, 0.0001, 0, 0, 10, 0, 0]
        let mesh = ThreeMF.Mesh(box(.zero, SIMD3(10, 6, 4)) + sliver)
        #expect(mesh.vertices.count == 8)
        #expect(mesh.triangles.count == 12)
        // every edge is used once each way, so the solid is closed and faces outwards
        var uses: [SIMD2<Int32>: Int] = [:]
        for t in mesh.triangles { for e in [SIMD2(t.x, t.y), SIMD2(t.y, t.z), SIMD2(t.z, t.x)] { uses[e, default: 0] += 1 } }
        #expect(uses.values.allSatisfy { $0 == 1 })
        #expect(uses.keys.allSatisfy { uses[SIMD2($0.y, $0.x)] == 1 })
    }

    @Test func partsStandOnTheBedWithoutTouching() {
        let sizes: [SIMD3<Float>] = [SIMD3(10, 6, 4), SIMD3(80, 20, 3), SIMD3(5, 5, 50), SIMD3(30, 40, 2)]
        let meshes = sizes.map { ThreeMF.Mesh(box(SIMD3(-7, 3, -12), $0)) }  // all in one place
        let spots = zip(meshes, ThreeMF.placed(meshes)).map { mesh, move in (low: mesh.low &+ move, high: mesh.high &+ move) }
        for (i, a) in spots.enumerated() {
            #expect(a.low.z == 0 && a.low.x >= 0 && a.low.y >= 0)
            for b in spots.dropFirst(i + 1) {
                #expect(a.high.x + 5000 <= b.low.x || b.high.x + 5000 <= a.low.x || a.high.y + 5000 <= b.low.y || b.high.y + 5000 <= a.low.y)
            }
        }
    }

    // one STL has the parts where the 3MF puts them, whole
    @Test func anSTLHasThePartsInTheSamePlaces() {
        let items = [SIMD3<Float>(10, 6, 4), SIMD3(8, 20, 3)].map { ThreeMF.Item(name: "x", positions: box(SIMD3(-7, 3, -12), $0), color: 0) }
        let positions = STL.read(ThreeMF.stl(items)), meshes = items.map { ThreeMF.Mesh($0.positions) }
        #expect(positions.count == 2 * 12 * 9)
        let both = [Array(positions[..<108]), Array(positions[108...])].map { ThreeMF.Mesh($0) }
        for (mesh, (part, move)) in zip(both, zip(meshes, ThreeMF.placed(meshes))) {
            #expect(mesh.low == part.low &+ move && mesh.high == part.high &+ move && mesh.triangles.count == 12)
        }
    }

    @Test func numbersAreMillimetres() {
        #expect([0, 5, -45, 678, 12345, -1000, 20].map { ThreeMF.mm($0) } == ["0", "0.005", "-0.045", "0.678", "12.345", "-1", "0.020"])
    }

    @Test func namesAndColoursAreWritten() throws {
        let xml = ThreeMF.model(title: "A & B", [.init(name: "lid <1> \"x\"", positions: box(.zero, .one), color: 0xff), .init(name: "base", positions: box(.zero, .one), color: 0xc8553d),
                                                 .init(name: "café", positions: box(.zero, .one), color: 0xff)])
        let doc = try XMLDocument(data: xml)
        func values(_ path: String) throws -> [String] { try doc.nodes(forXPath: path).map { $0.stringValue ?? "" } }
        #expect(try values("//*[local-name()='metadata'][@name='Title']") == ["A & B"])
        #expect(try values("//*[local-name()='object']/@name") == ["lid <1> \"x\"", "base", "café"])
        #expect(try values("//*[local-name()='base']/@displaycolor") == ["#0000FF", "#C8553D"])
        #expect(try values("//*[local-name()='object']/@pindex") == ["0", "1", "0"])
        #expect(try values("//*[local-name()='item']/@objectid") == (try values("//*[local-name()='object']/@id")))
    }

    @Test func aBigFileIsCompressed() {
        let data = Data(String(repeating: "<vertex x=\"1\" y=\"2\" z=\"3\"/>\n", count: 5000).utf8)
        #expect(ThreeMF.packed([("a", data)]).count < data.count / 10)
    }

    // read back by the system's unzip, which checks each file's size and checksum
    @Test func theZipIsWhole() throws {
        #expect(ThreeMF.crc32(Data("123456789".utf8)) == 0xcbf43926)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-\(UUID().uuidString).3mf")
        defer { try? FileManager.default.removeItem(at: file) }
        try ThreeMF.write(title: "Box", [.init(name: "box", positions: box(.zero, .one), color: 0)]).write(to: file)
        func unzip(_ arguments: [String]) throws -> (Int32, String) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            process.arguments = arguments
            process.standardOutput = pipe
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }
        #expect(try unzip(["-tq", file.path]).0 == 0)
        #expect(try unzip(["-Z1", file.path]).1.split(separator: "\n") == ["[Content_Types].xml", "_rels/.rels", "3D/3dmodel.model"])
        #expect(try unzip(["-p", file.path, "3D/3dmodel.model"]).1.contains("<object id=\"2\" type=\"model\" name=\"box\""))
    }
}
