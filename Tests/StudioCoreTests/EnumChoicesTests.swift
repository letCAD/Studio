import Testing
@testable import StudioCore

@Suite struct EnumChoicesTests {
    private let fin = """
        import LetCAD

        struct Fin: Solid {
            enum Tabs: String, CaseIterable {
                case two = "Two tabs", fcs = "FCS II"  // the usual ones
                case futures

                var count: Int { switch self { case .two: 2; default: 1 } }
            }
            var tabs = Tabs.futures
            var depth = 120  // 80...160

            var body: some Solid { Box(depth) }
        }
        """

    @Test func anEnumIsAChoiceByName() throws {
        let scan = scanSizes(["Fin.swift": fin])
        let mark = try #require(scan.marks.first)
        #expect(scan.problems.isEmpty && scan.marks.map(\.key) == ["tabs", "depth"])
        #expect(mark.names == ["two", "fcs", "futures"] && mark.titles == ["Two tabs", "FCS II", "Futures"])
        #expect(mark.value == 2 && mark.choices == [0, 1, 2] && mark.group == "Fin" && mark.label == "Tabs" && !mark.toggle)
    }

    @Test func itIsFoundWhereSwiftFindsIt() {
        let texts = [
            "Kinds.swift": "enum Tip {\n    case round,\n         flat\n}\nenum Load { case none, some(Double) }\nenum One { case only }\nenum Side { case a, b }",
            "Fin.swift": """
                struct Fin {
                    enum Side { case left, right }
                    struct Tab { var side: Side = .right }
                    var tip: Tip = .flat
                    var load = Load.none
                    var one = One.only
                    var edge = Edge.top
                    var start = Tip.standard
                    let kept = Tip.round
                    private var hidden = Tip.round
                    var worked: Tip { .round }
                    var other = Tab.Side.left
                    /* var old = Tip.round */
                    func make() { var tip = Tip.round }
                }
                struct Rib {
                    var side = Fin.Side.left
                    var own = Side.b
                }
                """,
        ]
        let marks = scanSizes(texts).marks
        #expect(marks.map { "\($0.owner).\($0.field) \($0.names?[Int($0.value)] ?? "")" } == ["Tab.side right", "Fin.tip flat", "Rib.side left", "Rib.own b"])
    }

    @Test func aCommentNamesItOrFoldsItAway() {
        let marks = scanSizes(["Fin.swift": """
            enum Tip { case round, flat }
            struct Fin {
                var a = Tip.round  // choice: Shape of the tip
                // advanced
                var b = Tip.round
                var c = Tip.round  // advanced: Tuning: Other tip
                // advanced tips are for racing
                var d = Tip.round  // choice of the shaper
            }
            """]).marks
        #expect(marks.map { "\($0.group): \($0.label)" } == ["Fin: Shape of the tip", "Fin: B", "Tuning: Other tip", "Fin: D"])
        #expect(marks.map(\.advanced) == [false, true, true, false])
    }

    @Test func pickingOneWritesItsName() throws {
        for (line, new) in [("var tabs = Tabs.futures", "var tabs = Tabs.fcs"), ("var tabs: Tabs = .futures  // é", "var tabs: Tabs = .fcs  // é")] {
            let texts = ["Fin.swift": fin.replacing("var tabs = Tabs.futures", with: line)]
            let sizes = [(key: "tabs", owner: "Fin", field: "tabs")]
            let old = texts["Fin.swift"]!.components(separatedBy: "\n")
            let at = try #require(old.firstIndex { $0.contains(line) })
            let places = SizePlaces.find(texts: texts, sizes: sizes, hunks: ["Fin.swift": [GitHunk(at: at, count: 1, old: ["    var tabs = Tabs.two"])]])
            #expect(places["tabs"]?.committed == 0 && places["tabs"]?.old == "futures")
            #expect(SizePlaces.unsaved(values: ["tabs": 2], standard: ["tabs": 0], places: places).isEmpty)
            let edit = try #require(SizePlaces.unsaved(values: ["tabs": 1], standard: ["tabs": 2], places: places).first)
            #expect(old[at].slice(utf16: 0, edit.column) + edit.new + old[at].slice(utf16: edit.column + edit.old.utf16.count, old[at].utf16.count) == "    " + new)
            #expect(edit.swapsCases(in: texts) && !edit.swapsValues)
            func swaps(_ line: Int, _ new: String) -> Bool { NumberEdit(file: "Fin.swift", line: line, column: edit.column, old: "futures", new: new).swapsCases(in: texts) }
            #expect(!swaps(at, "other") && !swaps(at - 1, "two"))
        }
    }

    @Test func theProgramIsToldTheCase() throws {
        let marks = scanSizes(["Fin.swift": fin]).marks
        let asking = SizeAsking(marks, in: ["Fin.swift": fin])
        #expect(asking.texts["Fin.swift"]?.contains("var tabs = code2cadChoice(0, [Tabs.two, Tabs.fcs, Tabs.futures], Tabs.futures)\n") == true)
        #expect(asking.answers.contains(#"case 0: return Double(["two", "fcs", "futures"].firstIndex(of: "futures") ?? 2)"#))
        // the live program follows another one in the code without a compile
        let live = LiveCode(["Fin.swift": fin])
        let told = live.changes(to: LiveCode(["Fin.swift": fin.replacing("Tabs.futures", with: "Tabs.fcs")]))
        #expect(told?.values.first == "fcs")
        #expect(live.changes(to: LiveCode(["Fin.swift": fin.replacing("Tabs.futures", with: ".fcs")])) == nil)
        #expect(live.changes(to: LiveCode(["Fin.swift": fin.replacing("case futures", with: "case futures, none")])) == nil)
        let place = try #require(told?.keys.first), both = SizeAsking(marks, in: live.asking())
        #expect(both.texts["Fin.swift"]?.contains(#"code2cadChoice(0, [Tabs.two, Tabs.fcs, Tabs.futures], code2cadCase(\#(place), ["two": Tabs.two, "fcs": Tabs.fcs, "futures": Tabs.futures], Tabs.futures))"#) == true)
        #expect(both.answers.contains("firstIndex(of: code2cadNumbers[\(place)] ?? \"futures\")"))
    }
}
