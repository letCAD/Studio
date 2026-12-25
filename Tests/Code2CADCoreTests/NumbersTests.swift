import Testing
@testable import Code2CADCore

@Suite struct NumbersTests {
    private func changes(_ a: String, _ b: String) -> [Int: String]? { NumberCode(a).changes(to: NumberCode(b)) }
    private func live(_ text: String) -> [String] { NumberCode(text).numbers.filter(\.live).map(\.text) }

    @Test func onlyNumbersChanged() {
        #expect(changes("Box(20, 3).fillet(3)", "Box(20, 3).fillet(4.5)") == [2: "4.5"])
        #expect(changes("a.offset(z: 4)", "a.offset(z: -4)") == [0: "-4"])
        #expect(changes("Box(2) // 5 mm\n", "Box( 2 )// 6 mm") == nil)  // spacing inside the brackets counts, comments don't
        #expect(changes("Box(2) // 5 mm\nCone(3)", "Box(2) // 6 mm\nCone(4)") == [1: "4"])
        #expect(changes("var color: Color = \"#e8994a\"\nlet a = 1", "var color: Color = \"#000000\"\nlet a = 2") == nil)  // made once, in no struct
        #expect(changes("struct A { var color: Color = \"#e8994a\"\nlet a = 1 }", "struct A { var color: Color = \"#000000\"\nlet a = 2 }") == [0: "2"])
    }

    @Test func otherChangesNeedACompile() {
        #expect(changes("Box(2).fillet(3)", "Box(2).chamfer(3)") == nil)
        #expect(changes("Box(2)", "Box(2).fillet(1)") == nil)
        #expect(changes("Box(2)", "Box()") == nil)
        #expect(changes("Text(\"M3\")", "Text(\"M4\")") == nil)
        #expect(changes("a - 1", "a + 1") == nil)
    }

    @Test func numbersThatCantBeTold() {
        #expect(live("static let a = 3\nvar b = 4") == [])  // outside a type, both are made once
        #expect(live("struct A {\n static let a = 3 + f(1)\n  .g(2)\n var b = 4\n static func c(_ d: Double = 5) { 6 }\n static var e: Double { 7 }\n}") == ["4", "5", "6", "7"])
        #expect(live("func f() { switch a { case 1: b(2)\n case .c(3): d(4) } }") == ["2", "4"])
        #expect(live("enum E: Int { case a = 1\n var b: Int { 2 } }") == ["2"])
        #expect(live("func f() { if #available(macOS 13, *) {\n g(1) } }") == ["1"])
        #expect(live("func f() { g($0.1, a.0, x2, 0xff, 3.mm, 1_000, 2e-3) }") == ["1000", "2e-3"])
        #expect(live("func f() { for i in 0..<6 { g(1...3) } }") == ["0", "6", "1", "3"])
        #expect(live(#"func f() { g("\(h("a", 1)) 2", 3) /* 4 /* 5 */ */ }"#) == ["3"])
    }

    @Test func aProgramThatJustStartedIsToldWhatIsMadeOnce() {
        let (a, b) = (NumberCode("let depth = 0.6"), NumberCode("let depth = 0.7"))
        #expect(a.changes(to: b) == nil)
        #expect(a.changes(to: b, fresh: true) == [0: "0.7"])
        #expect(LiveCode(["A.swift": "let depth = 0.6"]).asking() == ["A.swift": "let depth = code2cadDecimal(0, 0.6)"])
        #expect(NumberCode("enum E: Int { case a = 1 }").changes(to: NumberCode("enum E: Int { case a = 2 }"), fresh: true) == nil)
    }

    @Test func aSwitchIsToldToo() {
        #expect(changes("struct A { var a = true\n var b: Bool = false }", "struct A { var a = false\n var b: Bool = false }") == [0: "false"])
        #expect(changes("struct A { var a = true }", "struct A { var a = 1 }") == nil)
        #expect(live("struct A { static let a = true\n func f(_ b: Bool = false) { while true { g(h: true) } } }") == ["false"])
        #expect(LiveCode(["A.swift": "struct A { var a = true }"]).asking() == ["A.swift": "struct A { var a = code2cadFlag(0, true) }"])
    }

    @Test func codeThatAsks() {
        #expect(LiveCode(["B.swift": "f(2, -1.5)", "A.swift": "g(1)", "code2cad.json": "3", "main.swift": "h(9)"]).asking()
            == ["A.swift": "g(code2cadWhole(0, 1))", "B.swift": "f(code2cadWhole(1, 2), code2cadDecimal(2, -1.5))"])
        #expect(LiveCode(["B.swift": "f(2)", "A.swift": "g(1)"]).changes(to: LiveCode(["B.swift": "f(3)", "A.swift": "g(1)"])) == [1: "3"])
        #expect(LiveCode(["B.swift": "f(2)"]).changes(to: LiveCode(["B.swift": "f(2)", "A.swift": "g(1)"])) == nil)
    }
}
