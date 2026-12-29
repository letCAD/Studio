import Foundation
import Testing
@testable import StudioServer

@Suite struct ServedFileTests {
    private let out = URL(fileURLWithPath: "/models/box/out"), previews = URL(fileURLWithPath: "/models/.build/preview-box-8000"), viewer = URL(fileURLWithPath: "/code2cad/viewer")

    private func served(_ path: String) -> String? {
        Served.file(path, out: out, previews: previews, viewer: viewer)?.file.path
    }

    // Examples/controller has a part called "mount screws", and the viewer showed nothing at all
    @Test func partNamesCanHaveSpacesAndOtherSigns() {
        #expect(served("/out/stl/reference/mount%20screws.stl") == "/models/box/out/stl/reference/mount screws.stl")
        #expect(served("/preview/3/stl/mount%20screws.stl") == "/models/.build/preview-box-8000/3/stl/mount screws.stl")
        #expect(served("/out/step/50%25%20lid%20%232%3F.step") == "/models/box/out/step/50% lid #2?.step")
        #expect(served("/out/stl/caf%C3%A9.stl") == "/models/box/out/stl/café.stl")
    }

    @Test func plainPathsStillWork() {
        #expect(served("/") == "/code2cad/viewer/index.html")
        #expect(served("/vendor/three.core.js") == "/code2cad/viewer/vendor/three.core.js")
        #expect(served("/out/stl/lid.stl") == "/models/box/out/stl/lid.stl")
        #expect(served("/out/3mf/lid.3mf") == "/models/box/out/3mf/lid.3mf")
    }

    // a folder of the page with the name of one of the model's would hide its files
    @Test func everyFileOfThePageIsServed() throws {
        let page = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources/StudioServer/viewer").standardizedFileURL
        let files = try FileManager.default.subpathsOfDirectory(atPath: page.path).filter { [".js", ".css", ".html"].contains(where: $0.hasSuffix) }
        #expect(files.contains("instant-preview/show-preview.js"))
        for file in files { #expect(served("/" + file) == "/code2cad/viewer/" + file) }
    }

    @Test func nothingOutsideTheFoldersIsServed() {
        for path in ["/out/../code2cad.json", "/out/%2e%2e/code2cad.json", "/out/..%2fcode2cad.json", "/out/%2E%2E%2Fcode2cad.json",
                     "/%2e%2e/secret.json", "/out/%252e%252e/%2e%2e/code2cad.json", "/out/lid.stl%00.json", "/out/%zz.stl", "/out/key.pem"] {
            #expect(served(path) == nil, "\(path)")
        }
    }
}
