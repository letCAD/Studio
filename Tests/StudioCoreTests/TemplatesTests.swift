import StudioCore
import Testing

private let sizes = [
    TemplateCode.Size(key: "height", owner: "Fin", field: "height", min: 80, max: 150),
    TemplateCode.Size(key: "base", owner: "Fin", field: "base", min: 100, max: 130),
    TemplateCode.Size(key: "Fin.sweep", owner: "Fin", field: "sweep", min: -10, max: 45),
    TemplateCode.Size(key: "tabs", owner: "Fin", field: "tabs", min: 1, max: 3, choices: [1, 2, 3], isWhole: true),
    TemplateCode.Size(key: "glassed", owner: "Fin", field: "glassed", min: 0, max: 1),
    TemplateCode.Size(key: "tip", owner: "Fin", field: "tip", min: 0, max: 2, choices: [0, 1, 2], cases: ["round", "flat", "sharp"]),
]

private func find(_ code: String) -> [Template] {
    TemplateCode.find(in: ["Fin.swift": "import LetCAD\n\nstruct Fin: Solid {\n    var height = 116  // 80...150\n}\n\nextension Fin {\n\(code)\n}\n"], sizes: sizes)
}

@Suite struct TemplatesTests {
    @Test func theValuesOfANamedVersion() throws {
        let found = find("    static var bigRake: Fin { Fin(height: 118.5, sweep: -3, tabs: 2, glassed: true) }  // for { big waves")
        let rake = try #require(found.first)
        #expect(found.count == 1)
        #expect((rake.owner, rake.name, rake.label) == ("Fin", "bigRake", "Big rake"))
        #expect((rake.file, rake.line) == ("Fin.swift", 7))
        #expect(rake.values == ["height": 118.5, "Fin.sweep": -3, "tabs": 2, "glassed": 1])
        #expect(rake.problem == nil)
    }

    @Test(arguments: [
        "static let a = Fin(height: 90)", "public static let a: Fin = .init(height: 90)", "static var a: Self { return Self(height: 90) }",
        "static var a: Fin { .init(height: 90) }", "static let a = Fin.init(\n    // low\n    height: 90\n)", "static var a: Fin {\n    var fin = Fin()\n    fin.height = 90\n    return fin\n}",
    ])
    func everyWayToWriteIt(_ code: String) {
        #expect(find(code).map(\.values) == [["height": 90]])
    }

    @Test func anEnumByItsCase() {
        #expect(find("static var a: Fin { Fin(tip: .flat) }\nstatic var b: Fin { Fin(tip: Fin.Tip.sharp) }").map(\.values) == [["tip": 1], ["tip": 2]])
        #expect(find("static var a: Fin { Fin(tip: .blunt) }").first?.problem == "tip is .blunt, and it can be .round, .flat, .sharp")
    }

    @Test func oneMadeFromAnother() {
        let found = find("""
            static var rake: Fin { Fin(height: 118, sweep: 38) }
            static var tall: Fin { var fin = rake; fin.height = 140; return fin }
            static var same: Fin { .tall }
            """)
        #expect(found.map(\.values) == [["height": 118, "Fin.sweep": 38], ["height": 140, "Fin.sweep": 38], ["height": 140, "Fin.sweep": 38]])
    }

    @Test func whatOnlyOthersSetStays() {
        let found = find("static var rake: Fin { Fin(height: 118, sweep: 38) }\nstatic var pivot: Fin { Fin(base: 105, sweep: 22) }")
        #expect(found.map(\.stays) == [["base"], ["height"]])
    }

    @Test(arguments: [
        ("Fin()", "sets no sizes"), ("Fin(height: 200)", "80 to 150"), ("Fin(tabs: 4)", "1, 2, 3"), ("Fin(height: 100 + 8)", "height is not a plain number"),
        ("Fin(edge: 2)", "edge has no slider"), ("Fin(height: 90).tall()", "Studio can only read"), ("a", "made from itself"),
    ])
    func whyOneCantBeChosen(_ code: String, _ why: String) throws {
        let one = try #require(find("static var a: Fin { \(code) }").first)
        #expect(one.problem?.contains(why) == true, "\(one.problem ?? "none")")
        #expect(one.values.isEmpty || one.problem == nil)
    }

    @Test func whatTheMenuSays() throws {
        let found = find("static var rake: Fin { Fin(height: 118, sweep: 38) }\nstatic var pivot: Fin { Fin(base: 105) }\nstatic var plain: Fin { Fin() }")
        func menu(_ values: [String: Double], _ chosen: [String: String] = [:]) throws -> TemplateMenu {
            let menus = TemplateMenu.all(found, values: values, chosen: chosen, labels: ["base": "Base"])
            #expect(menus.count == 1)
            return try #require(menus.first)
        }
        let plain = "Plain can't be chosen. It sets no sizes: write the ones it should have"
        let start = ["height": 116.0, "base": 112, "Fin.sweep": 33], rake = ["height": 118.0, "base": 105, "Fin.sweep": 38]
        #expect(try menu(start).title == "Choose…")
        #expect(try menu(start, ["Fin": "rake"]).title == "Rake, changed")
        #expect(try menu(start).notes == [plain])
        #expect(try menu(rake).at?.name == "rake")
        #expect(try menu(rake).notes == ["Rake doesn't set Base, which stays as it was", plain])
        #expect(try menu(rake, ["Fin": "pivot"]).title == "Pivot")
    }

    @Test func otherStaticsAreNotTemplates() {
        #expect(find("static let wall = 3\nstatic var tab: Tab { Tab(height: 3) }\nfunc a() { struct B { static let c = Fin(height: 90) } }\n// static var old: Fin { Fin(height: 90) }").isEmpty)
        #expect(TemplateCode.find(in: ["Lid.swift": "extension Lid { static var a: Lid { Lid(height: 90) } }"], sizes: sizes).isEmpty)
    }
}
