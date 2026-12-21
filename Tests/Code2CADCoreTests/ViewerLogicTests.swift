import Code2CADCore
import Foundation
import Testing

// The logic both viewers share: the browser page asks the server for it, the Mac app calls it directly.
// Each was checked against the page's JavaScript it replaces, on the examples, before that was removed.

private let model = """
    import Shapes

    struct Model {
        var cap = Cap()
        var body = Body()
    }

    struct Cap: Solid {
        // code2cad: 1...5 Cap: Height
        var height: Double = 2.5
        // code2cad: 10...40 Cap: Diameter
        var diameter: Double = 20
        // code2cad: color cap
        var color = "#e8994a"

        var body: some Solid {
            Cylinder(d: diameter, h: height).rounded(0.4, edges: .top)
        }
    }

    struct Body: Solid {
        // code2cad: 10...80 Body: Length
        var length: Double = 40
        // code2cad: color
        var color = "#5b8ec4"

        var body: some Solid { Box(length, 10, wall(length)) }

        func wall(_ l: Double) -> Double { l / 10 }
    }
    """

@Suite struct RelatedSizesTests {
    @Test func aLayerReadsTheSizesOfItsOwnStruct() throws {
        let related = try #require(RelatedSizes(texts: ["Model.swift": model], file: "Model.swift", find: "struct Cap", levels: 1))
        #expect(related.reads(owner: "Cap", field: "height"))
        #expect(related.reads(owner: "Cap", field: "diameter"))
        #expect(!related.reads(owner: "Body", field: "length"))
    }

    @Test func itFollowsTheFunctionsItCalls() throws {
        let related = try #require(RelatedSizes(texts: ["Model.swift": model], file: "Model.swift", find: "struct Body", levels: 1))
        #expect(related.reads(owner: "Body", field: "length"))
        #expect(!related.reads(owner: "Cap", field: "height"))
    }

    @Test func codeThatIsntThereGivesNothing() {
        #expect(RelatedSizes(texts: ["Model.swift": model], file: "Model.swift", find: "struct Lid") == nil)
        let byLayer = RelatedSizes.byLayer(texts: ["Model.swift": model],
                                           layers: [("Cap", "Model.swift", "struct Cap"), ("Lid", "Model.swift", "struct Lid"), ("Bought", nil, nil)],
                                           sizes: [("cap.height", "Cap", "height"), ("body.length", "Body", "length")])
        #expect(byLayer == ["Cap": ["cap.height"]])
    }
}

@Suite struct SizePlacesTests {
    let sizes = [(key: "cap.height", owner: "Cap", field: "height"), (key: "body.length", owner: "Body", field: "length")]

    @Test func aSizeIsItsVarLineAfterItsStruct() throws {
        let places = SizePlaces.find(texts: ["Model.swift": model], sizes: sizes)
        let height = try #require(places["cap.height"])
        #expect(height.file == "Model.swift")
        #expect(height.line == 9)
        #expect(height.column == "    var height: Double = ".utf16.count)
        #expect(height.old == "2.5")
        #expect(height.committed == 2.5)
        #expect(places["body.length"]?.old == "40")
    }

    @Test func theLastCommitsValueComesFromGit() {
        let hunk = GitHunk(at: 9, count: 1, old: ["    var height: Double = 3"])
        let places = SizePlaces.find(texts: ["Model.swift": model], sizes: sizes, hunks: ["Model.swift": [hunk]])
        #expect(places["cap.height"]?.committed == 3)
        #expect(places["body.length"]?.committed == 40)
    }

    @Test func slidersWriteOnlyWhatTheCodeDoesntHave() {
        let places = SizePlaces.find(texts: ["Model.swift": model], sizes: sizes)
        let edits = SizePlaces.unsaved(values: ["cap.height": 3.1234567, "body.length": 40], standard: ["cap.height": 2.5, "body.length": 35], places: places)
        #expect(edits == [NumberEdit(file: "Model.swift", line: 9, column: 25, old: "2.5", new: "3.123457")])
        #expect(numberText(12) == "12")
        #expect(numberText(2.1) == "2.1")
    }
}

@Suite struct ColorTests {
    let marks = [
        ColorMark(key: "cap.color", owner: "Cap", field: "color", file: "Model.swift", value: "#e8994a", parts: ["cap"], line: 13, column: 16),
        ColorMark(key: "body.color", owner: "Body", field: "color", file: "Model.swift", value: "#5b8ec4", parts: [], line: 23, column: 16),
    ]

    @Test func partsLayersAndSlidersGetTheirMarks() {
        let colors = ColorAssignment(marks: marks,
                                     parts: [("cap", nil, "Cap"), ("body", nil, "Body"), ("body_rib", 0x123456, "Body")],
                                     layers: [("Cap", "Model.swift", "struct Cap"), ("Body", "Model.swift", "struct Body")],
                                     sizes: [("cap.height", "Cap"), ("body.length", "Body"), ("gap", "Model")])
        #expect(colors.parts == ["cap": "cap.color", "body": "body.color"])  // a colour from code2cad.json beats the layer's
        #expect(colors.layers == ["Cap": "cap.color", "Body": "body.color"])
        #expect(colors.sizes == ["cap.height": "Cap", "body.length": "Body"])
    }

    // Shapes' `.color("#…")`: the text gives the mark, a build says which parts each call painted
    @Test func colorCallsAreMarksAndPaintThePartsABuildSays() {
        let code = """
            struct Cup: Solid {
                var body: some Solid {
                    Cylinder(d: 30, h: 5).color("#5b8ec4")
                        .subtracting { Cylinder(d: 20, h: 4) }
                        .color( "#E8994A" ).part("cup")
                    // Box(10).color("#000000") is commented out
                    Box(10).color(shade)  // not a literal, so it can't be picked
                }
            }
            """
        let scan = scanSizes(["Cup.swift": code])
        #expect(scan.problems.isEmpty)
        #expect(scan.colors.map(\.key) == ["Cup.swift:3:36", "Cup.swift:5:19"])  // where Swift's #line and #column put the call
        #expect(scan.colors.map(\.value) == ["#5b8ec4", "#E8994A"])
        #expect(scan.colors.allSatisfy { $0.call == true && $0.owner == "Cup" && $0.parts.isEmpty })
        let line = code.split(separator: "\n", omittingEmptySubsequences: false)[2]
        #expect(String(line.dropFirst(scan.colors[0].column).prefix(7)) == "#5b8ec4")  // where the picker writes

        let marks = scan.colors + [ColorMark(key: "Lid.color", owner: "Lid", field: "color", file: "Lid.swift", value: "#123456", parts: ["lid"], line: 1, column: 16)]
        let colors = ColorAssignment(marks: marks,
                                     parts: [("cup", 0x5b8ec4, "Cup"), ("lid", 0xffffff, "Lid"), ("moved", 0xe8994a, "Cup"), ("plain", 0x111111, "Cup")],
                                     layers: [("Cup", "Cup.swift", "struct Cup"), ("Lid", "Lid.swift", "struct Lid")], sizes: [],
                                     code: ["cup": CodeColor(rgb: 0x5b8ec4, file: "Cup.swift", line: 3, column: 36),
                                            "lid": CodeColor(rgb: 0xffffff, file: "Cup.swift", line: 3, column: 36),  // a mark naming the part wins
                                            "moved": CodeColor(rgb: 0xe8994a, file: "Cup.swift", line: 5, column: 30),  // edited on its line since the build
                                            "plain": CodeColor(rgb: 0x111111)])  // `.part(_:color:)`, nothing to pick
        #expect(colors.parts == ["cup": "Cup.swift:3:36", "lid": "Lid.color", "moved": "Cup.swift:5:19"])
        #expect(colors.layers == ["Lid": "Lid.color"])  // the Cup layer's parts don't share one
        // its layer's swatch picks the call when the layer's parts all share it
        let alone = ColorAssignment(marks: scan.colors, parts: [("cup", 0x5b8ec4, "Cup")], layers: [("Cup", "Cup.swift", "struct Cup")], sizes: [],
                                    code: ["cup": CodeColor(rgb: 0x5b8ec4, file: "Cup.swift", line: 3, column: 36)])
        #expect(alone.parts == ["cup": "Cup.swift:3:36"])
        #expect(alone.layers == ["Cup": "Cup.swift:3:36"])
        // a call names no parts, but it is never taken for its struct's layer colour, as a marked `var` is
        #expect(ColorAssignment(marks: scan.colors, parts: [("cup", nil, "Cup")], layers: [("Cup", "Cup.swift", "struct Cup")], sizes: []).parts.isEmpty)
    }

    @Test func partNamesMatchWithStars() {
        #expect(glob("screw*", "screw_m3"))
        #expect(glob("*_left", "arm_left"))
        #expect(glob("a*b*c", "a_b_c"))
        #expect(!glob("a*b", "ab_c"))
        #expect(glob("cap", "cap") && !glob("cap", "caps"))
    }
}

@Suite struct FitListTests {
    @Test func overlapsCloseAndExpectedPairs() {
        let fits = [
            FitList.Fit(a: "cap", b: "body", kind: "overlap", distance: 0, volume: 1.234),
            FitList.Fit(a: "lid", b: "body", kind: "gap", distance: 0.1, volume: 0),
            FitList.Fit(a: "battery", b: "cup", kind: "touch", distance: 0, volume: 0, expected: true),
            FitList.Fit(a: "far", b: "body", kind: "gap", distance: 0.5, volume: 0),
        ]
        let summary = FitList.summary(fits, gap: nil, buildGap: 0.2, reach: 1)
        #expect(summary.text == "1 overlap, 1 too close")
        #expect(summary.items.map(\.kind) == ["overlap", "close", "expected"])
        #expect(summary.items.map(\.amount) == ["1.23 mm³", "0.10 mm", "touching"])
        #expect(summary.items[0].key == "cap / body")
        #expect(FitList.summary(fits, gap: 0.05, buildGap: 0.2, reach: 1).text == "1 overlap")
        #expect(FitList.summary(fits, gap: 5, buildGap: 0.2, reach: 1).gap == 1)
    }
}

@Suite struct EdgeRuleTests {
    @Test func theRuleGoesIntoTheCallsEdges() throws {
        let caret = model.utf16Offset(of: model.range(of: "rounded(0.4")!.upperBound)
        let call = try #require(EdgeRules.call(in: model, at: caret))
        #expect(call.line == 17)
        let edit = EdgeRules.edit(model, rule: ".top.and(.circles)", call: call.start, selection: [caret, caret])
        #expect(apply(edit, model).contains(".rounded(0.4, edges: .top.and(.circles))"))
    }

    @Test func aCallWithoutEdgesGetsThemLast() throws {
        let text = "Box(10)\n    .rounded(2)  // \"é\" (\n"
        #expect(EdgeRules.call(in: text, at: 1) == nil)  // on another line
        #expect(EdgeRules.call(in: text, at: 20)?.start == 12)
        let edit = EdgeRules.edit(text, rule: ".vertical", call: 12, selection: [0, 0])
        #expect(apply(edit, text) == "Box(10)\n    .rounded(2, edges: .vertical)  // \"é\" (\n")
    }

    @Test func withoutACallItGoesAtTheCaret() {
        let text = "let rule = \n"
        #expect(EdgeRules.call(in: text, at: 11) == nil)
        #expect(apply(EdgeRules.edit(text, rule: ".top", call: nil, selection: [11, 11]), text) == "let rule = .top\n")
    }

    private func apply(_ edit: EdgeRules.Edit, _ text: String) -> String {
        var units = Array(text.utf16)
        units.replaceSubrange(edit.from..<edit.to, with: Array(edit.insert.utf16))
        return String(decoding: units, as: UTF16.self)
    }
}

@Suite struct CompletionTests {
    let library = """
        public struct Cylinder: Solid {
            public init(d: Double, h: Double, center: Bool = false) {}
        }
        public enum Edges {
            case top, bottom, vertical
        }
        extension Solid {
            public func rounded(_ radius: Double, edges: Edges = .all) -> some Solid { self }
            public var volume: Double { 0 }
        }
        """

    @Test func theLibrarysNamesAreReadFromItsSources() {
        let symbols = Completion.symbols([library])
        #expect(symbols.globals.map(\.shown) == ["Cylinder", "Cylinder(d: Double, h: Double, center: Bool)", "Cylinder(d: Double, h: Double)", "Edges"])
        #expect(symbols.globals[2].insert == "Cylinder(d: ${d}, h: ${h})")
        #expect(symbols.members.map(\.name).sorted() == ["bottom", "rounded", "rounded", "top", "vertical", "volume"])
    }

    @Test func whatFitsAtTheCaret() throws {
        let symbols = Completion.symbols([library])
        let text = "let a = Cyl"
        let answer = try #require(Completion.suggest(text, caret: text.utf16.count, texts: [text], symbols: symbols))
        #expect(answer.from == 8)
        #expect(answer.entries.first?.name == "Cylinder")
        let member = "x.rounded(1, edges: .t"
        let types = try #require(Completion.suggest(member, caret: member.utf16.count, texts: [member], symbols: symbols))
        #expect(types.entries.first?.name == "top")
        #expect(Completion.suggest("// Cyl", caret: 6, texts: [], symbols: symbols) == nil)  // not in a comment
        #expect(Completion.suggest("\"Cyl", caret: 4, texts: [], symbols: symbols) == nil)  // nor in a string
    }
}

@Suite struct SurfaceChangeTests {
    // a box as triangles
    func box(_ x: Float, _ y: Float, _ z: Float, at z0: Float = 0) -> [Float] {
        let c = { (i: Int, j: Int, k: Int) -> [Float] in [i == 0 ? 0 : x, j == 0 ? 0 : y, k == 0 ? z0 : z0 + z] }
        let faces = [[(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)], [(0, 0, 1), (0, 1, 1), (1, 1, 1), (1, 0, 1)], [(0, 0, 0), (0, 0, 1), (1, 0, 1), (1, 0, 0)],
                     [(0, 1, 0), (1, 1, 0), (1, 1, 1), (0, 1, 1)], [(0, 0, 0), (0, 1, 0), (0, 1, 1), (0, 0, 1)], [(1, 0, 0), (1, 0, 1), (1, 1, 1), (1, 1, 0)]]
        return faces.flatMap { f in [f[0], f[1], f[2], f[0], f[2], f[3]].flatMap { c($0.0, $0.1, $0.2) } }
    }

    @Test func aLongerBoxChangesItsEnd() throws {
        let found = SurfaceChanges.find([.init(name: "body", before: box(20, 10, 5), after: box(22, 10, 5)), .init(name: "lid", before: box(20, 10, 2, at: 5), after: box(20, 10, 2, at: 5))],
                                        anchorsBefore: nil, anchorsAfter: nil)
        #expect(found.map(\.name) == ["body"])
        #expect(found[0].moves == false)
        #expect(found[0].positions.count == 4824)  // as the page found it
    }

    @Test func aPartThatOnlyMovesIsShownMoving() {
        let found = SurfaceChanges.find([.init(name: "lid", before: box(20, 10, 2, at: 5), after: box(20, 10, 2, at: 6))], anchorsBefore: nil, anchorsAfter: nil)
        #expect(found.map(\.name) == ["lid"])
        #expect(found[0].moves)
    }

    @Test func stlRoundTrip() {
        let triangles = box(1, 2, 3)
        #expect(STL.read(STL.write(triangles)) == triangles)
        #expect(STL.read(Data("solid x\nfacet normal 0 0 1\nouter loop\nvertex 0 0 0\nvertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\n".utf8)) == [0, 0, 0, 1, 0, 0, 0, 1, 0])
    }
}

@Suite struct SketchShaderTests {
    let tree = #"{"op":"subtract","a":{"op":"box","size":[10,20,5],"round":[0,0,0]},"b":{"op":"place","m":[1,0,0,2,0,1,0,0,0,0,1,1],"child":{"op":"cylinder","r":2,"h":10,"round":[0,0,0]}}}"#

    @Test func glslAsTheBrowserHadIt() throws {
        let compiled = SketchShader.compile(try JSONDecoder().decode(SketchNode.self, from: Data(tree.utf8)))
        #expect(compiled.source == "float n1(vec3 p) {\n  return sdBox(xf(0, p), vec3(U[3].x, U[3].y, U[3].z), vec3(U[3].w, U[4].x, U[4].y));\n}\n"
            + "float n3(vec3 p) {\n  return sdCylinder(xf(5, p), U[8].x, U[8].y, U[8].z, U[8].w);\n}\n"
            + "float n0(vec3 p) {\n  float d = n1(p); return d > 0.5 ? d : max(d, -n3(p));\n}\nfloat shape(vec3 p) { return n0(p); }")
        #expect(compiled.numbers == [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 10, 20, 5, 0, 0, 0, 0, 0, 1, 0, 0, -2, 0, 1, 0, 0, 0, 0, 1, -1, 2, 10, 0, 0])
    }

    @Test func metalReadsTheSameNumbers() throws {
        let node = try JSONDecoder().decode(SketchNode.self, from: Data(tree.utf8))
        let metal = SketchShader.compile(node, for: .metal)
        #expect(metal.numbers == SketchShader.compile(node).numbers)
        #expect(metal.source.contains("float n0(float3 p, constant float4* U) {\n  float d = n1(p, U); return d > 0.5 ? d : max(d, -n3(p, U));\n}"))
        #expect(metal.source.contains("sdBox(xf(U, 0, p), float3(U[3].x, U[3].y, U[3].z)"))
        #expect(metal.source.hasSuffix("float shape(float3 p, constant float4* U) { return n0(p, U); }"))
        #expect(!metal.source.contains("vec"))
    }
}
