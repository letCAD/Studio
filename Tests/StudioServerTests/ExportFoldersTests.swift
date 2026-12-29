import Foundation
import Testing
import OCCTSwift
import StudioCore
@testable import StudioServer

// two printed boxes apart and a bought one, built as `c2c build` does
private struct TwoBoxes: Design {
    static var parameters: [Parameter<TwoBoxes>] { [] }
    var painted: [String: PartPaint] = [:]  // as letCAD gives them
    func paints(only: Set<String>?) -> [String: PartPaint] { painted }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly {
        func box(_ x: Double) throws -> Shape { try #require(Shape.box(origin: SIMD3(x, 0, 0), width: 10, height: 6, depth: 4)) }
        return Assembly(parts: [("lid", try box(0)), ("base", try box(30))], references: [("board", try box(60))],
                        clashes: [], notes: [], info: [], anchors: nil)
    }
}

@Suite struct ExportFolderTests {
    private func built(draft: Bool, config json: String = "{}", colors: [ColorMark] = [], only: Set<String>? = nil) throws -> (URL, StudioServer.Report) {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-export-\(UUID().uuidString)")
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        return (out, try build(TwoBoxes(), config: config, colors: colors, into: out, draft: draft, only: only))
    }

    private func exists(_ out: URL, _ file: String) -> Bool {
        FileManager.default.fileExists(atPath: out.appendingPathComponent(file).path)
    }

    // so git sees no change when there is none
    @Test func thePrebuiltModelIsTheSameEachTime() throws {
        let (out, first) = try built(draft: false), (again, second) = try built(draft: false)
        defer { for folder in [out, again] { try? FileManager.default.removeItem(at: folder) } }
        #expect(first.id != second.id)
        #expect(try first.prebuilt() == second.prebuilt())
        #expect(first.shownFiles.sorted() == ["edges/base.json", "edges/lid.json", "edges/reference/board.json", "stl/base.stl", "stl/lid.stl", "stl/reference/board.stl"])
        for file in first.shownFiles { #expect(try Data(contentsOf: out.appendingPathComponent(file)) == Data(contentsOf: again.appendingPathComponent(file)), "\(file)") }
        let read = try JSONDecoder().decode(StudioServer.Report.self, from: first.prebuilt())
        #expect(read.parts.map(\.name) == ["lid", "base"] && !read.draft)
    }

    @Test func stlAndStepGoInTheirOwnFolders() throws {
        let (out, report) = try built(draft: false)
        defer { try? FileManager.default.removeItem(at: out) }
        #expect(report.parts.map(\.file) == ["stl/lid.stl", "stl/base.stl"])
        #expect(report.references.map(\.file) == ["stl/reference/board.stl"])
        for file in ["stl/lid.stl", "stl/base.stl", "step/lid.step", "step/base.step", "stl/reference/board.stl", "step/reference/board.step", "3mf/lid.3mf", "3mf/base.3mf", "plate.3mf", "assembly.step", "report.json"] {
            #expect(exists(out, file), "\(file) is missing")
        }
        for file in ["lid.stl", "lid.step", "reference"] { #expect(!exists(out, file), "\(file) is in the old place") }
    }

    @Test func aDraftWritesNoStepFolder() throws {
        let (out, _) = try built(draft: true)
        defer { try? FileManager.default.removeItem(at: out) }
        #expect(exists(out, "stl/lid.stl"))
        #expect(!exists(out, "step"))
        #expect(!exists(out, "assembly.step"))
        #expect(!exists(out, "3mf"))
        #expect(!exists(out, "plate.3mf"))
    }

    // what the viewer downloads: in the colours of the code now, and only of a whole, exact model
    @Test func thePlateIsDownloadedInItsColoursNow() throws {
        func blue(_ value: String) -> ColorMark { ColorMark(key: "Lid.color", owner: "Lid", field: "color", file: "Model.swift", value: value, parts: ["lid"], line: 0, column: 0) }
        let (out, _) = try built(draft: false, colors: [blue("#0000ff")])
        defer { try? FileManager.default.removeItem(at: out) }
        let plate = out.appendingPathComponent("plate.3mf")
        #expect(try currentExport(plate, colors: [blue("#0000ff")]) == Data(contentsOf: plate))
        #expect(try currentExport(plate, colors: [blue("#ff0000")]) != Data(contentsOf: plate))
        let stl = STL.read(try #require(currentExport(out.appendingPathComponent("plate.stl"), colors: [])))
        #expect(stl.count == 2 * 12 * 9)  // the two printed boxes, not the bought one
        #expect(currentExport(out.appendingPathComponent("assembly.step"), colors: []) == nil)
        #expect(currentExport(out.appendingPathComponent("stl/lid.stl"), colors: []) == nil)

        for (draft, only) in [(true, nil), (false, ["lid"])] as [(Bool, Set<String>?)] {
            let (out, _) = try built(draft: draft, only: only)
            defer { try? FileManager.default.removeItem(at: out) }
            for name in ["plate.3mf", "plate.stl"] { #expect(currentExport(out.appendingPathComponent(name), colors: []) == nil) }
        }
    }

    // the plate has what is printed, in the viewer's colours: the lid's from the code, the base's from code2cad.json
    @Test func thePlateHoldsThePrintedPartsNamedAndColoured() throws {
        let json = ##"{"title": "Two boxes", "layers": [{"label": "Case", "color": "#ff0000", "parts": ["lid", "base"]}], "parts": [{"match": "base", "color": "#00ff00"}]}"##
        let lid = ColorMark(key: "Lid.color", owner: "Lid", field: "color", file: "Model.swift", value: "#0000ff", parts: ["lid"], line: 0, column: 0)
        let (out, report) = try built(draft: false, config: json, colors: [lid])
        defer { try? FileManager.default.removeItem(at: out) }
        #expect(report.partColors([lid]) == ["lid": 0x0000ff, "base": 0x00ff00, "board": 0xd9c65a])
        func model(_ file: String) throws -> String {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            process.arguments = ["-p", out.appendingPathComponent(file).path, "3D/3dmodel.model"]
            process.standardOutput = pipe
            try process.run()
            return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        }
        func all(_ text: String, _ find: Regex<(Substring, Substring)>) -> [String] { text.matches(of: find).map { String($0.1) } }
        let plate = try model("plate.3mf")
        #expect(all(plate, /<object [^>]*name="([^"]*)"/) == ["lid", "base"])
        #expect(all(plate, /displaycolor="([^"]*)"/) == ["#0000FF", "#00FF00"])
        #expect(plate.matches(of: #/<vertex /#).count == 16 && plate.matches(of: #/<triangle /#).count == 24)
        #expect(all(try model("3mf/base.3mf"), /displaycolor="([^"]*)"/) == ["#00FF00"])
    }

    // the lid takes the colour marked in the code, the base code2cad.json's, the board its layer's
    @Test func theAssemblyStepHoldsEveryPartNamedAndColoured() throws {
        let json = #"""
        {"title": "Two boxes", "layers": [{"label": "Case", "color": "#ff0000", "parts": ["lid", "base"]}], "parts": [{"match": "base", "color": "#00ff00"}]}
        """#
        let lid = ColorMark(key: "Lid.color", owner: "Lid", field: "color", file: "Model.swift", value: "#0000ff", parts: ["lid"], line: 0, column: 0)
        let (out, report) = try built(draft: false, config: json, colors: [lid])
        defer { try? FileManager.default.removeItem(at: out) }
        #expect(report.problems.isEmpty, "\(report.problems)")
        let file = out.appendingPathComponent("assembly.step")
        #expect(exists(out, "assembly.step"))
        #expect(exists(out, "step/lid.step"), "the part STEPs are still written")

        let doc = try Document.loadSTEP(from: file)
        #expect(doc.lengthUnit?.name == "mm", "not in millimetres: \(String(describing: doc.lengthUnit))")
        let roots = doc.rootNodes
        #expect(roots.count == 1, "one assembly, not loose parts")
        let root = try #require(roots.first)
        #expect(root.name == "Two boxes")
        #expect(root.isAssembly)
        #expect(root.children.map(\.name) == ["lid", "base", "reference"])
        let reference = try #require(root.children.last)
        #expect(reference.referredNode?.children.map(\.name) ?? reference.children.map(\.name) == ["board"])

        // the colour sits on the part, which each instance refers to
        func rgb(_ node: AssemblyNode) -> Int? {
            guard let c = (node.color ?? node.referredNode?.color)?.sRGB else { return nil }
            return [c.red, c.green, c.blue].reduce(0) { $0 << 8 | Int(($1 * 255).rounded()) }
        }
        let byName = Dictionary(root.children.map { ($0.name ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        #expect(byName["lid"].flatMap(rgb) == 0x0000ff)
        #expect(byName["base"].flatMap(rgb) == 0x00ff00)
        let board = try #require((reference.referredNode ?? reference).children.first)
        #expect(rgb(board) == 0xd9c65a)  // not printed, the layer code2CAD makes for bought parts

        // shapes where the model has them: the base 30 mm along
        let bounds = try #require(byName["base"]?.shape?.bounds)
        #expect(abs(bounds.min.x - 30) < 1e-3 && abs(bounds.max.x - 40) < 1e-3)
    }

    // the names CAD lists, as written in each file: twice, since OpenCascade counted up over the files of one run
    @Test func stepProductsHaveTheNameOfTheirPart() throws {
        for _ in 0..<2 {
            let (out, _) = try built(draft: false, config: #"{"title": "Two boxes"}"#)
            defer { try? FileManager.default.removeItem(at: out) }
            func names(_ file: String, _ entity: Regex<(Substring, Substring)>) throws -> [String] {
                try String(contentsOf: out.appendingPathComponent(file), encoding: .utf8).matches(of: entity).map { String($0.1) }
            }
            let product = /= PRODUCT\('([^']*)'/, instance = /NEXT_ASSEMBLY_USAGE_OCCURRENCE\('[^']*','([^']*)'/
            #expect(try names("step/lid.step", product) == ["lid"])
            #expect(try names("step/base.step", product) == ["base"])
            #expect(try names("step/reference/board.step", product) == ["board"])
            #expect(try names("assembly.step", product) == ["Two boxes", "lid", "base", "reference", "board"])
            #expect(try names("assembly.step", instance).sorted() == ["base", "board", "lid", "reference"])
            let lid = try Shape.loadSTEP(fromPath: out.appendingPathComponent("step/lid.step").path)
            #expect(lid.solidCount == 1 && abs((lid.volume ?? 0) - 240) < 1e-6)
        }
    }

    // a solid's own colour is over code2cad.json's, under a `code2cad: color` that names the part, and follows its line in the code
    @Test func theAssemblyStepHasTheColoursOfTheSolids() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-export-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let config = try JSONDecoder().decode(Config.self, from: Data(##"{"parts": [{"match": "*", "color": "#00ff00"}]}"##.utf8))
        let marks = [ColorMark(key: "Lid.color", owner: "Lid", field: "color", file: "Model.swift", value: "#0000ff", parts: [], line: 0, column: 0),
                     ColorMark(key: "Any.board", owner: "Any", field: "board", file: "Model.swift", value: "#ff00ff", parts: ["board"], line: 1, column: 0)]
        let model = TwoBoxes(painted: ["lid": PartPaint(rgb: 0xffffff, owner: "Lid"), "base": PartPaint(rgb: 0xff0000), "board": PartPaint(rgb: 0xffff00)])
        let report = try build(model, config: config, colors: marks, into: out, draft: false)
        #expect(report.parts.map(\.color) == [0xffffff, 0xff0000])
        let doc = try Document.loadSTEP(from: out.appendingPathComponent("assembly.step"))
        let root = try #require(doc.rootNodes.first)
        let reference = try #require(root.children.last)
        let nodes = root.children.dropLast() + ((reference.referredNode ?? reference).children)
        let rgb = nodes.map { node in ((node.color ?? node.referredNode?.color)?.sRGB).map { [$0.red, $0.green, $0.blue].reduce(0) { $0 << 8 | Int(($1 * 255).rounded()) } } }
        #expect(rgb == [0x0000ff, 0xff0000, 0xff00ff])
        // what other CAD apps read is the colour itself, 0x808080 as 0.502
        let grey = AssemblyItem(name: "grey", shape: try #require(Shape.box(origin: .zero, width: 1, height: 1, depth: 1)), color: 0x808080)
        try writeAssemblySTEP(title: "Grey", parts: [grey], references: [], to: out.appendingPathComponent("grey.step"))
        let written = try String(contentsOf: out.appendingPathComponent("grey.step"), encoding: .utf8)
        let red = try #require(written.firstMatch(of: /COLOUR_RGB\('',([0-9.]+)/)).1
        #expect(abs((Double(red) ?? 0) - 128.0 / 255) < 1e-3)
        withExtendedLifetime(doc) {}  // its nodes don't keep it
    }

    @Test func aFocusedBuildWritesNoAssembly() throws {
        let (out, _) = try built(draft: false, only: ["lid"])
        defer { try? FileManager.default.removeItem(at: out) }
        #expect(exists(out, "step/lid.step"))
        #expect(exists(out, "3mf/lid.3mf"))
        #expect(!exists(out, "assembly.step"))
        #expect(!exists(out, "plate.3mf"))
    }
}

// a plate with holes, and how often it was made and whether as a draft
private final class Asked: @unchecked Sendable { var drafts: [Bool] = [] }

private struct Plate: Design {
    static var parameters: [Parameter<Plate>] { [] }
    static var hasOwnDraft: Bool { false }
    var asked = Asked()
    var threaded = false
    func preview(only: Set<String>?) -> String? { #"{"issues":[\#(threaded ? #""The thread is not in the instant preview""# : "")]}"# }
    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly {
        asked.drafts.append(draft)
        let box = try #require(Shape.box(width: 40, height: 30, depth: 6)), hole = try #require(Shape.cylinder(radius: 9, height: 40))
        let ball = try #require(Shape.sphere(radius: 7)?.translated(by: SIMD3(0, 0, 30)))
        return Assembly(parts: [("plate", try #require(box.subtracting(hole)))], references: [("ball", ball)], clashes: [], notes: [], info: [], anchors: nil)
    }
}

@Suite struct KeptShapesTests {
    private func files(_ folder: URL) throws -> [String: Data] {
        let names = try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".stl") || $0.hasPrefix("edges/") && $0.hasSuffix(".json") }
        return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Data(contentsOf: folder.appendingPathComponent($0))) })
    }

    private func build(_ plate: Plate, _ shapes: KeptShapes?, draft: Bool, into folder: URL) throws -> [String: Data] {
        _ = try StudioServer.build(plate, config: JSONDecoder().decode(Config.self, from: Data("{}".utf8)), into: folder, draft: draft, quick: true, shapes: shapes)
        return try files(folder)
    }

    // the mesh a shape keeps from the draft would otherwise end up in the exact files
    @Test func theExactModelIsMadeFromTheDraftsShapesAndIsTheSame() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-kept-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let plate = Plate(), shapes = KeptShapes()
        let draft = try build(plate, shapes, draft: true, into: out.appendingPathComponent("draft"))
        let exact = try build(plate, shapes, draft: false, into: out.appendingPathComponent("exact"))
        #expect(plate.asked.drafts == [false])
        #expect(exact.count == 4)
        let alone = try build(Plate(), nil, draft: false, into: out.appendingPathComponent("alone"))
        for (file, data) in alone where file.hasSuffix(".stl") { #expect(exact[file] == data, "\(file) is not the same") }
        func lines(_ data: Data?) throws -> [[[Double]]] {
            let edges = try JSONDecoder().decode(EdgeLines.self, from: #require(data))
            return [edges.sharp, edges.smooth]
        }
        for (file, data) in alone where file.hasSuffix(".json") { #expect(try lines(exact[file]) == lines(data), "\(file) is not the same") }
        #expect(exact["stl/plate.stl"] != draft["stl/plate.stl"])
    }

    @Test func aModelWithAThreadIsMadeAgainForTheExactOne() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-kept-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let plate = Plate(threaded: true), shapes = KeptShapes()
        _ = try build(plate, shapes, draft: true, into: out)
        _ = try build(plate, shapes, draft: false, into: out)
        #expect(plate.asked.drafts == [true, false])
    }

    // the pink areas are found between a draft and the parts of it that another size touches
    @Test func aDraftIsMadeFromAnEarlierOne() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-earlier-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let first = out.appendingPathComponent("first"), next = out.appendingPathComponent("next")
        _ = try build(Plate(), nil, draft: true, into: first)
        let earlier = try #require(EarlierDraft(first))
        let node = { (x: Int) in #"{"op":"place","m":[1,0,0,\#(x),0,1,0,0,0,0,1,0],"child":{"op":"box"}}"# }
        let preview = { (x: Int) in #"{"issues":[],"parts":[{"name":"plate","opaque":false,"node":\#(node(0))},{"name":"ball","opaque":false,"node":\#(node(x))}]}"# }
        let touched = try #require(TouchedParts.between(preview(0), preview(5)))
        let made = try #require(try earlier.changed(touched, into: next) { _ in throw BuildError("nothing has to be built") })
        #expect(made.focus == ["ball"] && made.parts.isEmpty && made.references.map(\.name) == ["ball"])
        let mesh = { (folder: URL) in STL.read(try Data(contentsOf: folder.appendingPathComponent("stl/reference/ball.stl"))) }
        let (before, after) = (try mesh(first), try mesh(next))
        #expect(zip(before, after).enumerated().allSatisfy { n, p in abs(p.1 - p.0 - (n % 3 == 0 ? 5 : 0)) < 1e-4 })
        let changes = try #require(ChangedPart.find(first, next, by: 5))
        #expect(changes.map(\.name) == ["ball"] && changes[0].moves)
    }

    // the draft takes the plate from the model before, and the exact model has both parts made for it
    @Test func aDraftTakesThePartsThatAreTheSame() throws {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("code2cad-reused-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out) }
        let config = try JSONDecoder().decode(Config.self, from: Data("{}".utf8)), folder = { (name: String) in out.appendingPathComponent(name) }
        _ = try StudioServer.build(Shelf(), config: config, into: folder("first"), draft: false, quick: true)
        let next = Shelf(length: 14, height: 9), shapes = KeptShapes()
        let touched = try #require(TouchedParts.between(Shelf().drawn, next.drawn))
        #expect(touched.others == ["peg"] && Array(touched.moved.keys) == ["ball"])
        let earlier = try #require(EarlierDraft(folder("first")))
        let reused = try #require(ReusedParts(earlier, touched, drawing: 0))
        let draft = try StudioServer.build(next, config: config, into: folder("draft"), draft: true, shapes: shapes, reused: reused)
        #expect(next.asked.built == [["peg"]])
        #expect(draft.parts.map(\.name) == ["plate", "peg"] && draft.references.map(\.name) == ["ball"] && draft.focus == nil && draft.problems.isEmpty)
        #expect(try files(folder("draft"))["stl/plate.stl"] == files(folder("first"))["stl/plate.stl"])

        let exact = try StudioServer.build(next, config: config, into: folder("exact"), draft: false, quick: true, shapes: shapes, reused: reused)
        #expect(next.asked.built == [["peg"], ["ball", "plate"]])
        let whole = try StudioServer.build(Shelf(length: 14, height: 9), config: config, into: folder("whole"), draft: false, quick: true)
        #expect(exact.parts.map(\.name) == whole.parts.map(\.name) && exact.parts.map(\.volume) == whole.parts.map(\.volume) && exact.problems == whole.problems)
        let (made, expected) = (try files(folder("exact")), try files(folder("whole")))
        for (file, data) in expected where file.hasSuffix(".stl") { #expect(made[file] == data, "\(file) is not the same") }
        // where the ball is now, in the draft too
        for (one, other) in zip(try mesh("draft", out), try mesh("whole", out)) { #expect(abs(one - other) < 0.1) }
    }

    private func mesh(_ name: String, _ out: URL) throws -> [Double] {
        let size = try #require(STL.size([Data(contentsOf: out.appendingPathComponent("\(name)/stl/reference/ball.stl")), Data(contentsOf: out.appendingPathComponent("\(name)/stl/plate.stl"))]))
        return [size.x, size.y, size.z]
    }
}

private final class Built: @unchecked Sendable { var built: [[String]?] = [] }

// three parts, that say in the preview what they are
private struct Shelf: Design {
    static var parameters: [Parameter<Shelf>] { [] }
    static var hasOwnDraft: Bool { false }
    var length = 10.0, height = 5.0
    let asked = Built()

    func preview(only: Set<String>?) -> String? { drawn }
    var drawn: String {
        #"{"issues":[],"parts":[{"name":"plate","opaque":false,"ghost":false,"node":{"op":"box"}},{"name":"peg","opaque":false,"ghost":false,"node":{"op":"cylinder","h":\#(length)}},{"name":"ball","opaque":false,"ghost":true,"node":{"op":"place","m":[1,0,0,0,0,1,0,0,0,0,1,\#(height)],"child":{"op":"sphere"}}}]}"#
    }

    func assemble(draft: Bool, only: Set<String>?) throws -> Assembly {
        asked.built.append(only?.sorted())
        let ball = try #require(Shape.sphere(radius: 3)?.translated(by: SIMD3(0, 0, height)))
        let parts = [("plate", try #require(Shape.box(width: 40, height: 30, depth: 6))), ("peg", try #require(Shape.cylinder(radius: 2, height: length)))]
        return Assembly(parts: parts.filter { only?.contains($0.0) ?? true }, references: only?.contains("ball") ?? true ? [("ball", ball)] : [], clashes: [], notes: [], info: [], anchors: nil)
    }
}
