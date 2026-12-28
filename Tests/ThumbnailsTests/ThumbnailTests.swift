import Code2CADCore
import Foundation
import Testing
@testable import Thumbnails

@Suite struct ThumbnailTests {
    // a box's twelve triangles
    private func box(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> [SIMD3<Float>] {
        let p: [SIMD3<Float>] = (0..<8).map { i in
            SIMD3(i & 1 == 0 ? from.x : to.x, i & 2 == 0 ? from.y : to.y, i & 4 == 0 ? from.z : to.z)
        }
        let faces: [[Int]] = [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]
        return faces.flatMap { f in [f[0], f[1], f[2], f[0], f[2], f[3]].map { p[$0] } }
    }

    private func pixel(_ picture: Picture, _ x: Int, _ y: Int) -> [Int] {
        let at = (y * picture.width + x) * 4
        return picture.pixels[at..<at + 4].map(Int.init)
    }

    @Test func fillsThePictureAndLeavesTheRestClear() throws {
        let cube = Picture.Solid(corners: box(.zero, SIMD3(20, 20, 20)), color: 0xC03020)
        let picture = try #require(Picture([cube], from: SIMD3(1, -1.3, 0.8), width: 80, height: 60))
        #expect(pixel(picture, 0, 0) == [0, 0, 0, 0])
        let middle = pixel(picture, 40, 30)
        #expect(middle[3] == 255 && middle[0] > 2 * middle[1])  // red
        let rows = (0..<60).filter { y in (0..<80).contains { pixel(picture, $0, y)[3] > 0 } }
        #expect(rows.first! <= 9 && rows.last! >= 50)
    }

    @Test func whatIsInFrontHidesTheRest() throws {
        let red = Picture.Solid(corners: box(SIMD3(0, 0, 0), SIMD3(20, 5, 20)), color: 0xC02020)
        let blue = Picture.Solid(corners: box(SIMD3(0, 10, 0), SIMD3(20, 15, 20)), color: 0x2020C0)
        for solids in [[red, blue], [blue, red]] {
            let front = try #require(Picture(solids, from: SIMD3(0, -1, 0), width: 40, height: 30)), back = try #require(Picture(solids, from: SIMD3(0, 1, 0), width: 40, height: 30))
            #expect(pixel(front, 20, 15)[0] > pixel(front, 20, 15)[2])
            #expect(pixel(back, 20, 15)[0] < pixel(back, 20, 15)[2])
        }
    }

    @Test func nothingToSeeIsNoPicture() {
        #expect(Picture([], from: SIMD3(1, 1, 1), width: 8, height: 6) == nil)
        #expect(Picture.corners(stl: Data("solid text".utf8)) == nil)
    }

    // a package with one model, and what a build of it wrote
    private func project() throws -> URL {
        let top = FileManager.default.temporaryDirectory.appendingPathComponent("thumbnail-\(UUID().uuidString)").resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: top.appendingPathComponent("Sources/cube"), withIntermediateDirectories: true)
        try "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"cube\", targets: [.executableTarget(name: \"cube\")])\n"
            .write(to: top.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try "import LetCAD\nstruct Cube: Solid { var body: some Solid { Box(1) } }\n".write(to: top.appendingPathComponent("Sources/cube/Cube.swift"), atomically: true, encoding: .utf8)
        return top
    }

    private func build(_ top: URL, _ name: String, color: Int, focus: Bool = false, at date: Date) throws {
        let folder = top.appendingPathComponent(".build/preview-cube-8787/\(name)")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("stl"), withIntermediateDirectories: true)
        try STL.write(box(.zero, SIMD3(9, 9, 9)).flatMap { [$0.x, $0.y, $0.z] }).write(to: folder.appendingPathComponent("stl/cube.stl"))
        let report = """
            {"parts": [{"name": "cube", "file": "stl/cube.stl", "layer": "Cube", "color": \(color)}], "references": [], \(focus ? "\"focus\": [\"cube\"]," : "")
             "layers": [{"label": "Cube", "color": 0, "visible": true}], "views": [{"label": "Angle", "direction": [1, -1.3, 0.8]}]}
            """
        let file = folder.appendingPathComponent("report.json")
        try report.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
    }

    @Test func isOfTheLastWholeBuildAndKept() throws {
        let top = try project()
        defer { try? FileManager.default.removeItem(at: top) }
        #expect(Thumbnail.png(of: top) == nil)  // never built

        let soon = Date() + 60
        try build(top, "1-exact", color: 0xC02020, at: soon)
        let red = try #require(Thumbnail.png(of: top))
        #expect(red.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(Thumbnail.png(of: top) == red)

        try build(top, "2-exact", color: 0x2020C0, focus: true, at: soon + 1)  // only some of the parts
        #expect(Thumbnail.png(of: top) == red)
        try build(top, "3-exact", color: 0x2020C0, at: soon + 2)
        let blue = try #require(Thumbnail.png(of: top))
        #expect(blue != red)

        try FileManager.default.removeItem(at: top.appendingPathComponent(".build/preview-cube-8787"))
        #expect(Thumbnail.png(of: top) == blue)  // kept when the builds are gone
    }

    @Test func onlyOfModelsTheListsShow() async throws {
        let top = try project()
        defer { try? FileManager.default.removeItem(at: top) }
        try build(top, "1-exact", color: 0xC02020, at: Date())
        func asked(under: URL?) async -> Data? {
            await withCheckedContinuation { done in Thumbnail.answer("/thumbnail?path=\(top.path)", under: under) { done.resume(returning: $0) } }
        }
        #expect(await asked(under: top.deletingLastPathComponent()) != nil)
        #expect(await asked(under: top) != nil)
        #expect(await asked(under: nil) == nil)
        #expect(await asked(under: top.appendingPathComponent("Sources")) == nil)
    }
}
