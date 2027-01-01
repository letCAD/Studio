import StudioCore
import Foundation
import Testing

// The logic both viewers share: the browser page asks the server for it, the Mac app calls it directly.
// Each was checked against the page's JavaScript it replaces, on the examples, before that was removed.

private let model = """
    import LetCAD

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
            Cylinder(d: diameter, h: height).fillet(0.4, edges: .top)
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

    @Test func aSizeWithoutATypeIsWrittenToo() throws {
        let hunk = GitHunk(at: 1, count: 1, old: ["    var side: Double = 30"])
        let places = SizePlaces.find(texts: ["Cube.swift": "struct Cube {\n    var side = 34\n}"], sizes: [(key: "side", owner: "Cube", field: "side")], hunks: ["Cube.swift": [hunk]])
        #expect(places["side"]?.committed == 30 && places["side"]?.text == "var side =")
        let edits = SizePlaces.unsaved(values: ["side": 34.5], standard: ["side": 34], places: places)
        #expect(edits == [NumberEdit(file: "Cube.swift", line: 1, column: 15, old: "34", new: "34.5")])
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

    @Test func anIntIsOnlyWrittenWhole() {
        let sizes = [(key: "rows", owner: "Bin", field: "rows")]
        let hunk = GitHunk(at: 1, count: 1, old: ["    var rows = 3.35  // 1...5"])  // the last commit had it as a Double
        let places = SizePlaces.find(texts: ["Bin.swift": "struct Bin {\n    var rows: Int = 2  // 1...5\n}"], sizes: sizes, hunks: ["Bin.swift": [hunk]])
        #expect(places["rows"]?.old == "2" && places["rows"]?.committed == 3)
        #expect(SizePlaces.unsaved(values: ["rows": 3.6], standard: ["rows": 2], places: places).map(\.new) == ["4"])
        #expect(SizePlaces.unsaved(values: ["rows": 2.2], standard: ["rows": 2], places: places).isEmpty)
    }

    @Test func aSwitchIsWrittenAsTrueOrFalse() {
        let sizes = [(key: "round", owner: "Cube", field: "round"), (key: "open", owner: "Cube", field: "open")]
        let code = "struct Cube {\n    var round = true  // toggle\n    var open: Bool = false\n}"
        let hunk = GitHunk(at: 1, count: 1, old: ["    var round = 0  // toggle"])  // the last commit had it as a number
        let places = SizePlaces.find(texts: ["Cube.swift": code], sizes: sizes, hunks: ["Cube.swift": [hunk]])
        #expect(places["round"]?.old == "true" && places["round"]?.committed == 0 && places["open"]?.committed == 0)
        #expect(SizePlaces.unsaved(values: ["round": 1, "open": 0], standard: ["round": 0, "open": 1], places: places).isEmpty)
        let edits = SizePlaces.unsaved(values: ["round": 0, "open": 1], standard: ["round": 1, "open": 0], places: places)
        #expect(edits == [NumberEdit(file: "Cube.swift", line: 2, column: 21, old: "false", new: "true"), NumberEdit(file: "Cube.swift", line: 1, column: 16, old: "true", new: "false")])
    }

    @Test func negativeSizesAreReadWithTheirSign() throws {
        let code = """
        struct Recess {
            var across: Double = -20
        }
        """
        let sizes = [(key: "recess.across", owner: "Recess", field: "across")]
        let place = try #require(SizePlaces.find(texts: ["Recess.swift": code], sizes: sizes)["recess.across"])
        #expect(place.old == "-20")
        #expect(place.committed == -20)
        let hunk = GitHunk(at: 1, count: 1, old: ["    var across: Double = -18"])
        #expect(SizePlaces.find(texts: ["Recess.swift": code], sizes: sizes, hunks: ["Recess.swift": [hunk]])["recess.across"]?.committed == -18)
        let places = SizePlaces.find(texts: ["Recess.swift": code], sizes: sizes)
        let edits = SizePlaces.unsaved(values: ["recess.across": -15], standard: ["recess.across": -20], places: places)
        #expect(edits == [NumberEdit(file: "Recess.swift", line: 1, column: "    var across: Double = ".utf16.count, old: "-20", new: "-15")])
        #expect(edits.map(\.swapsValues) == [true])
    }

    @Test func aSizeThatMovedAmongChangedLinesKeepsItsCommittedNumber() {
        let code = "struct Cube {\n    var depth = 7\n    var side = 34\n}"
        let hunks = [GitHunk(at: 1, count: 1, old: ["    var side = 30"]), GitHunk(at: 2, count: 1)]
        #expect(SizePlaces.find(texts: ["Cube.swift": code], sizes: [(key: "side", owner: "Cube", field: "side")], hunks: ["Cube.swift": hunks])["side"]?.committed == 30)
    }

    @Test func onlyNumbersAreSwappedForNumbers() {
        func swaps(_ old: String, _ new: String) -> Bool { NumberEdit(file: "A.swift", line: 0, column: 0, old: old, new: new).swapsValues }
        #expect(swaps("15", "-20") && swaps("-20", "15") && swaps("-0.5", "-1.25") && swaps("2", "3.5"))
        #expect(!swaps("15", "--20") && !swaps("15", "-") && !swaps("15", "- 20") && !swaps("side", "3") && !swaps("3", "f()") && !swaps("3", "1234567"))
        #expect(swaps("true", "false") && swaps("false", "true") && !swaps("true", "0") && !swaps("1", "true") && !swaps("true", "f()"))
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

    // letCAD's own colours need no comment: the text gives the marks, a build says which parts they painted
    @Test func aSolidsColorAndColorCallsAreMarks() throws {
        let code = """
            struct Lid: Solid {
                var color: Color = "#e8994a"  // orange
                var body: some Solid { Box(10).color("#111111") }
            }
            struct Cup: Solid {
                var color: Color { "#5b8ec4" }
                // Box(10).color("#000000")
                var thick = true
            }
            struct Knob: Solid {
                var color: Color { thick ? "#ff0000" : "#00ff00" }
                var body: some Solid { Box(10).color(shade) }
            }
            struct Old: Solid {
                // code2cad: color old
                var color = "#222222"
            }
            struct Bare: Solid { 
                var color = "#333333"
                let accent = "#444444"
            }
            """
        let scan = scanSizes(["A.swift": code])
        #expect(scan.problems.isEmpty)
        #expect(scan.colors.map(\.key) == ["Lid.color", "A.swift:3:41", "Cup.color", "Old.color", "Bare.color"])
        #expect(scan.colors.map(\.value) == ["#e8994a", "#111111", "#5b8ec4", "#222222", "#333333"])
        #expect(scan.colors.map(\.parts) == [[], [], [], ["old"], []])
        let lines = code.components(separatedBy: "\n")
        for mark in scan.colors { #expect(String(lines[mark.line].dropFirst(mark.column).prefix(7)) == mark.value) }  // where the picker writes

        let paints = PartPaint.byPart([
            ("lid", PartPaint(rgb: 0xe8994a, owner: "Lid")), ("red_lid", PartPaint(rgb: 0xff0000, owner: "Lid")), ("old", PartPaint(rgb: 0, owner: "Lid")),
            ("pin", PartPaint(rgb: 0x111111, file: "A.swift", line: 3, column: 41)), ("moved", PartPaint(rgb: 0x111111, file: "A.swift", line: 3, column: 7)),
            ("knob", PartPaint(rgb: 0xff0000, owner: "Knob")),
        ], written: ["Lid": 0xe8994a, "Cup": 0x5b8ec4, "Old": 0x222222])
        #expect(paints["red_lid"]?.owner == nil)  // `Lid(color: "#ff0000")` doesn't follow the struct's line
        let parts = [("lid", 0xe8994a, "Lid"), ("red_lid", 0xff0000, "Red"), ("old", 0, "Old"), ("pin", 0x111111, "Pins"), ("moved", 0x111111, "Pins"), ("knob", 0xff0000, "Knob"), ("bare", nil, "Bare")] as [(String, Int?, String)]
        let layers = [("Lid", nil, nil), ("Red", "A.swift", "struct Lid"), ("Old", nil, nil), ("Pins", "A.swift", "struct Lid"), ("Knob", nil, nil), ("Bare", "A.swift", "struct Bare")] as [(String, String?, String?)]
        let colors = ColorAssignment(marks: scan.colors, parts: parts.map { (name: $0.0, json: $0.1, layer: $0.2) },
                                     layers: layers.map { (label: $0.0, file: $0.1, find: $0.2) }, sizes: [], paints: paints)
        // `old` is named by a `code2cad: color`, which wins; no Color in the build for `bare`, so its layer's struct colours it
        #expect(colors.parts == ["lid": "Lid.color", "old": "Old.color", "pin": "A.swift:3:41", "moved": "A.swift:3:41", "bare": "Bare.color"])
        #expect(colors.layers == ["Lid": "Lid.color", "Old": "Old.color", "Pins": "A.swift:3:41", "Bare": "Bare.color"])
        func color(_ name: String, _ marks: [ColorMark]) -> Int { colors.color(ofPart: name, json: paints[name]?.rgb, layer: "", marks: marks, layers: []) }
        #expect(color("red_lid", scan.colors) == 0xff0000)
        // a new colour in the text shows at once, and only where that line paints
        let edited = scanSizes(["A.swift": code.replacingOccurrences(of: "#e8994a", with: "#abcdef")]).colors
        #expect(color("lid", edited) == 0xabcdef)
        #expect(color("red_lid", edited) == 0xff0000)
    }

    // what the Mac app paints and the assembly STEP is coloured with
    @Test func aPartsColourIsItsMarkThenItsJsonThenItsLayers() {
        let colors = ColorAssignment(marks: marks,
                                     parts: [("cap", 0x111111, "Cap"), ("body", nil, "Body"), ("body_rib", 0x123456, "Body"), ("screw", nil, "Bought"), ("nut", nil, "Nowhere")],
                                     layers: [("Cap", "Model.swift", "struct Cap"), ("Body", "Model.swift", "struct Body"), ("Bought", nil, nil)],
                                     sizes: [])
        let layers = [(label: "Cap", color: 0xaaaaaa), (label: "Body", color: 0xbbbbbb), (label: "Bought", color: 0xd9c65a)]
        func color(_ name: String, _ json: Int?, _ layer: String) -> Int {
            colors.color(ofPart: name, json: json, layer: layer, marks: marks, layers: layers)
        }
        #expect(color("cap", 0x111111, "Cap") == 0xe8994a)  // marked for the part, over code2cad.json
        #expect(color("body", nil, "Body") == 0x5b8ec4)  // its layer's mark
        #expect(color("body_rib", 0x123456, "Body") == 0x123456)  // code2cad.json's, over the layer's mark
        #expect(color("screw", nil, "Bought") == 0xd9c65a)  // its layer's colour
        #expect(color("nut", nil, "Nowhere") == 0x8fa6bf)  // no layer at all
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

    // the quick check knows how deep, not how much
    @Test func overlapsOfTheQuickCheckSayHowDeep() {
        let fits = [
            FitList.Fit(a: "cap", b: "body", kind: "overlap", distance: 0, volume: 0, depth: 0.5),
            FitList.Fit(a: "lid", b: "body", kind: "touch", distance: 0, volume: 0, depth: 0.1),
        ]
        let summary = FitList.summary(fits, gap: nil, buildGap: 0.2, reach: 1)
        #expect(summary.items.map(\.amount) == ["0.50 mm deep", "touching"])
        #expect(summary.items.map(\.kind) == ["overlap", "close"])
        #expect(summary.items[1].title.hasPrefix("Touching, or in each other by 0.10 mm"))
    }
}

@Suite struct EdgeRuleTests {
    @Test func theRuleGoesIntoTheCallsEdges() throws {
        let caret = model.utf16Offset(of: model.range(of: "fillet(0.4")!.upperBound)
        let call = try #require(EdgeRules.call(in: model, at: caret))
        #expect(call.line == 17)
        let edit = EdgeRules.edit(model, rule: ".top.and(.circles)", call: call.start, selection: [caret, caret])
        #expect(apply(edit, model).contains(".fillet(0.4, edges: .top.and(.circles))"))
    }

    @Test func aCallWithoutEdgesGetsThemLast() throws {
        let text = "Box(10)\n    .fillet(2)  // \"é\" (\n"
        #expect(EdgeRules.call(in: text, at: 1) == nil)  // on another line
        #expect(EdgeRules.call(in: text, at: 20)?.start == 12)
        let edit = EdgeRules.edit(text, rule: ".vertical", call: 12, selection: [0, 0])
        #expect(apply(edit, text) == "Box(10)\n    .fillet(2, edges: .vertical)  // \"é\" (\n")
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
            public func fillet(_ radius: Double, edges: Edges = .all) -> some Solid { self }
            public var volume: Double { 0 }
        }
        """

    @Test func theLibrarysNamesAreReadFromItsSources() {
        let symbols = Completion.symbols([library])
        #expect(symbols.globals.map(\.shown) == ["Cylinder", "Cylinder(d: Double, h: Double, center: Bool)", "Cylinder(d: Double, h: Double)", "Edges"])
        #expect(symbols.globals[2].insert == "Cylinder(d: ${d}, h: ${h})")
        #expect(symbols.members.map(\.name).sorted() == ["bottom", "fillet", "fillet", "top", "vertical", "volume"])
    }

    @Test func whatFitsAtTheCaret() throws {
        let symbols = Completion.symbols([library])
        let text = "let a = Cyl"
        let answer = try #require(Completion.suggest(text, caret: text.utf16.count, texts: [text], symbols: symbols))
        #expect(answer.from == 8)
        #expect(answer.entries.first?.name == "Cylinder")
        let member = "x.fillet(1, edges: .t"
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
        #expect(found[0].travel.count == 4824 / 9 && found[0].travel.compactMap(\.self).allSatisfy { abs(abs($0) - 2) < 1e-6 })  // the end went 2 mm
        #expect(found[0].travel.contains { $0 != nil })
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
        let compiled = PreviewShader.compile(try JSONDecoder().decode(PreviewNode.self, from: Data(tree.utf8)))
        for empty in [#"{"op":"extrude","points":[],"h":5}"#, #"{"op":"revolve","points":[]}"#, #"{"op":"loft","z":[0,5],"sections":[[],[]]}"#] {
            let nothing = PreviewShader.compile(try JSONDecoder().decode(PreviewNode.self, from: Data(empty.utf8)))
            #expect(nothing.numbers.allSatisfy(\.isFinite) && nothing.source.contains("return 1e5;"))
        }
        #expect(compiled.source == "float n1(vec3 p) {\n  return sdBox(xf(0, p), vec3(U[3].x, U[3].y, U[3].z), vec3(U[3].w, U[4].x, U[4].y));\n}\n"
            + "float n3(vec3 p) {\n  return sdCylinder(xf(5, p), U[8].x, U[8].y, U[8].z, U[8].w);\n}\n"
            + "float n0(vec3 p) {\n  float d = n1(p); return d > 0.5 ? d : max(d, -n3(p));\n}\nfloat shape(vec3 p) { return n0(p); }")
        #expect(compiled.numbers == [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 10, 20, 5, 0, 0, 0, 0, 0, 1, 0, 0, -2, 0, 1, 0, 0, 0, 0, 1, -1, 2, 10, 0, 0])
    }

    @Test func metalReadsTheSameNumbers() throws {
        let node = try JSONDecoder().decode(PreviewNode.self, from: Data(tree.utf8))
        let metal = PreviewShader.compile(node, for: .metal)
        #expect(metal.numbers == PreviewShader.compile(node).numbers)
        #expect(metal.source.contains("float n0(float3 p, constant float4* U) {\n  float d = n1(p, U); return d > 0.5 ? d : max(d, -n3(p, U));\n}"))
        #expect(metal.source.contains("sdBox(xf(U, 0, p), float3(U[3].x, U[3].y, U[3].z)"))
        #expect(metal.source.hasSuffix("float shape(float3 p, constant float4* U) { return n0(p, U); }"))
        #expect(!metal.source.contains("vec"))
    }
}

@Suite struct RequirementTextTests {
    @Test func aQuickCheckThatCantTellDoesNotPass() {
        #expect(RequirementText.detail(status: "unsure", check: "gap", measured: 0.402, note: nil, spots: []) == "Nearest about 0.4 mm, too close to tell. Check measures it exactly")
        #expect(RequirementText.summary([("met", "gap"), ("unsure", "gap"), ("drives", nil)]) == "1 too close to tell")
        #expect(RequirementText.summary([("failed", "gap"), ("unsure", "gap")]) == "1 not met")
        #expect(RequirementText.summary([("met", "gap"), ("met", "wall")]) == "all 2 met")
    }

    @Test func whatHasAListIsNotSaidTwice() {
        let problems = ["requirement case: wall 1 mm: cup 0.8 mm thick", "overlap cup / cap: 12 mm3", "gap cup / cap: 0.1 mm, keep 0.2 mm", "cup / battery touch, keep 0.2 mm", "cup has no volume"]
        #expect(RequirementText.unlisted(problems, hasFits: true) == ["cup has no volume"])
        #expect(RequirementText.unlisted(problems, hasFits: false) == Array(problems.dropFirst()))
        #expect(RequirementText.unchecked(problems) == ["cup has no volume"])  // with the checks hidden
    }
}

@Suite struct TwistedShaderTests {
    @Test func aTwistIsTurnedBackToTheOutline() throws {
        let tree = #"{"op":"extrude","points":[-5,-1,5,-1,5,1,-5,1],"h":20,"degrees":90,"scale":0.5}"#
        let node = try JSONDecoder().decode(PreviewNode.self, from: Data(tree.utf8))
        let compiled = PreviewShader.compile(node)
        #expect(compiled.source.contains("cos(") && compiled.source.contains("sdOutline("))
        #expect(compiled.numbers.contains { abs($0 - .pi / 2) < 1e-6 })
        #expect(PreviewShader.compile(node, for: .metal).numbers == compiled.numbers)
        // only a size changed: the same shader with other numbers
        let more = try JSONDecoder().decode(PreviewNode.self, from: Data(tree.replacingOccurrences(of: "90", with: "45").utf8))
        #expect(PreviewShader.compile(more).source == compiled.source && PreviewShader.compile(more) != compiled)
        // and a straight one stays as it was
        let straight = try JSONDecoder().decode(PreviewNode.self, from: Data(#"{"op":"extrude","points":[-5,-1,5,-1,5,1],"h":20}"#.utf8))
        #expect(!PreviewShader.compile(straight).source.contains("cos("))
    }
}
