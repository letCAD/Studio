import Foundation
import StudioCore
import Testing

@testable import StudioEditing

// the seven kinds of code that the page's regular expressions read wrongly are marked with "was:"
@Suite struct OutlineTests {
    private func sketch(_ inside: String) -> String {
        "struct Plate {\n    let depth = 4\n    var outline: Outline {\n        Outline {\n\(inside)\n        }\n    }\n}\n"
    }

    // where the text is, as `#line` and `#column` count
    private func place(_ text: String, _ code: String, after: Int = 0, file: String = "Plate.swift") -> OutlineRequest.Place {
        let at = code.range(of: text)!.lowerBound, before = code[..<at]
        let start = before.lastIndex(of: "\n").map { code.index(after: $0) } ?? code.startIndex
        return .init(file: file, line: before.count { $0 == "\n" } + 1, column: code[start..<at].utf8.count + after + 1)
    }

    // the sides by their calls: `Line("a")`
    private func sides(_ calls: [String], _ code: String) -> [OutlineRequest.Side] {
        calls.map { call in
            let parts = call.split(separator: "\"")
            return .init(
                name: String(parts[1]), kind: call.hasPrefix("Arc") ? "arc" : "line", at: place(call, code, after: call.prefix { $0 != "(" }.utf8.count))
        }
    }

    private func read(_ code: String, _ calls: [String] = ["Line(\"a\""], rules: [String] = [], more: [RenameRequest.File] = []) -> OutlineAnswer.Read {
        readOutline(
            .init(
                module: "plate", code: [.init(path: "Sources/plate/Plate.swift", text: code)] + more, sides: sides(calls, code),
                rules: rules.map { place($0, code) }
            )
        ).read!
    }

    private func add(_ rule: String, _ code: String, _ calls: [String] = ["Line(\"a\""], names: [String] = ["a"]) -> OutlineAnswer {
        let sides = sides(calls, code)
        return readOutline(
            .init(
                module: "plate", code: [.init(path: "Sources/plate/Plate.swift", text: code)], sides: sides, rules: [],
                add: .init(sides: Array(sides.indices), names: names, rule: rule)))
    }

    // the code after it, or the problem
    private func after(_ rule: String, _ code: String, _ calls: [String] = ["Line(\"a\""], names: [String] = ["a"]) -> String {
        let answer = add(rule, code, calls, names: names)
        guard let added = answer.added else { return answer.problem ?? "?" }
        var lines = code.components(separatedBy: "\n")
        #expect(Array(lines[added.at..<added.at + added.remove.count]) == added.remove)
        lines.replaceSubrange(added.at..<added.at + added.remove.count, with: added.insert)
        #expect(lines[added.shown].contains(rule))
        return lines.joined(separator: "\n")
    }

    // MARK: - the names behind the sizes

    @Test func aRuleIsReadAcrossFromItsSide() {
        for (rule, text) in [
            ("a.length == depth", "depth"), ("depth == a.length", "depth"), ("a.length == self.depth", "depth"), ("a.heading == 180 - depth", "180 - depth"),
            ("a.length == depth / 2 + wall", "depth / 2 + wall"), ("a.center == [depth, 0]", "[depth, 0]"), ("a.length == max(depth, 3)", "max(depth, 3)"),
            ("a.length == pipe.outer * .pi", "pipe.outer * .pi"), ("a.radius == -depth", "-depth"),
            ("a.length == depth /* mm */", "depth"), ("a.length == depth  // mm", "depth"),  // was: the comment too
            ("a.length ==\n                depth", "depth"), ("a.length == depth\n                + wall", "depth + wall"),  // was: nothing
        ] as [(String, String)] {
            for made in ["let a = Line(\"a\")", "let a: Line = Line(\"a\")"] {  // was: nothing with the type
                let found = read(sketch("            \(made)\n            \(rule)"), rules: [rule]).rules[0]
                #expect(found?.text == text, "\(rule)")
            }
        }
    }

    @Test func aRuleWithoutANameAcrossHasNone() {
        for rule in [
            "a.horizontal", "a.start == .origin", "a.heading == 90", "a.length == b.length", "a.length == 2 * .pi", "a.length == Double.pi",
            "a.length == size()",
            "a.length == -4", "a.length == 1_000",
        ] {
            let found = read(sketch("            let a = Line(\"a\"), b = Line(\"b\")\n            \(rule)"), ["Line(\"a\"", "Line(\"b\""], rules: [rule])
                .rules[0]
            #expect(found?.pieces.isEmpty != false, "\(rule)")
            #expect((found?.number != nil) == (rule == "a.heading == 90"), "\(rule)")
        }
    }

    @Test func aNumberInARuleHasItsPlace() {
        let code = sketch("            let a = Line(\"a\"), é = 3; a.length == 12.5")
        #expect(read(code, rules: ["a.length"]).rules[0]?.number == .init(file: "Plate.swift", line: 4, column: 50, old: "12.5"))
        let round = sketch("            let bend = Arc(\"bend\", r: 4, turning: .right), hoop = Arc(\"hoop\", r: depth)")
        let sides = read(round, ["Arc(\"bend\"", "Arc(\"hoop\""]).sides
        #expect(sides[0].radius?.number == .init(file: "Plate.swift", line: 4, column: 38, old: "4"))
        #expect(sides[1].radius?.pieces == [.init(text: "depth", name: "depth", at: .init(file: "Plate.swift", line: 1, column: 16, old: "4"))])
    }

    @Test func aSumHasItsNamesInPieces() {
        let found = read(sketch("            let wall = 2\n            let a = Line(\"a\")\n            a.length == depth / 2 + wall"), rules: ["a.length"])
            .rules[0]
        #expect(found?.pieces.map(\.text) == ["depth", " / 2 + ", "wall"])
        #expect(found?.pieces.map(\.name) == ["depth", nil, "wall"])
        #expect(found?.pieces.map(\.at?.line) == [1, nil, 4])
        #expect(found?.line.line == 6)
    }

    // MARK: - where a name is declared

    private func declared(_ code: String, _ name: String = "w", more: [RenameRequest.File] = []) -> OutlineAnswer.Place? {
        read(code, rules: ["a.length"], more: more).rules[0]?.pieces.first { $0.name == name }?.at
    }

    private func of(_ property: String) -> String {
        "struct Plate {\n    \(property)\n    var outline: Outline {\n        Outline {\n            let a = Line(\"a\")\n            a.length == w\n        }\n    }\n}\n"
    }

    @Test func itsNumberIsFound() {
        for (property, column, old) in [
            ("let w = 4", 12, "4"), ("var w: Double = 4.5  // 1...9", 20, "4.5"), ("let v = 3, w = 4", 19, "4"),
            ("let w: Optional<Double> = 4", 30, "4"),  // was: not a number
        ] as [(String, Int, String)] { #expect(declared(of(property)) == .init(file: "Plate.swift", line: 1, column: column, old: old), "\(property)") }
        #expect(declared(of("let w =\n        4")) == .init(file: "Plate.swift", line: 2, column: 8, old: "4"))
    }

    // typing over these wouldn't work, so only their line is shown
    @Test func whatIsntAPlainNumberHasOnlyItsLine() {
        for property in ["let w = -4", "let w = 1_000", "let w = 2 * 3", "var w: Double { 4 }", "let w: Double", "let w = 0x10", "let w = 1e3"] {
            #expect(declared(of(property)) == .init(file: "Plate.swift", line: 1), "\(property)")
        }
    }

    @Test func theInnermostOneCounts() {
        let hidden =
            "struct Plate {\n    let w = 4\n    func outline(w: Double) -> Outline {\n        Outline {\n            let a = Line(\"a\")\n            a.length == w\n        }\n    }\n}\n"
        #expect(declared(hidden) == .init(file: "Plate.swift", line: 2))  // was: the number of the property
        #expect(declared(hidden.replacing("== w", with: "== self.w"))?.line == 1)
        #expect(declared(of("let w = 4").replacing("let a =", with: "let w = 7; let a ="))?.old == "7")
        #expect(declared(of("let w = 4") + "struct Other { let w = 9 }\n")?.old == "4")
        #expect(declared(of("// let w = 3\n    let t = \"let w = 5\"\n    let w = 4"))?.old == "4")
    }

    @Test func itCanBeInAnotherFile() {
        let code = of("let v = 1")
        func other(_ text: String) -> [RenameRequest.File] { [.init(path: "Sources/plate/Sizes.swift", text: text)] }
        #expect(
            declared(code, more: other("import LetCAD\nextension Plate {\n    static var x: Int { 1 }\n    var w: Double { 4 }\n}\n"))
                == .init(file: "Sizes.swift", line: 3))
        #expect(declared(code, more: other("let w = 4\n")) == .init(file: "Sizes.swift", line: 0, column: 8, old: "4"))
        #expect(declared(code, more: other("protocol Sized {}\nextension Sized { var w: Double { 4 } }\n"))?.line == 1)
        #expect(declared(code, more: other("struct A { let w = 4 }\nstruct B { let w = 5 }\n")) == nil)
        #expect(declared(code) == nil)
    }

    // MARK: - what a side is called

    @Test func aSideHasANameOrCanGetOne() {
        for (made, call, called, free) in [
            ("let base = Line(\"base\")", "Line(\"base\"", "base", []), ("let x: Line = Line(\"base\")", "Line(\"base\"", "x", []),
            ("let x =\n                Line(\"base\")", "Line(\"base\"", "x", []),  // was: none, and a rule broke the code
            ("Line(\"small end\")", "Line(\"small end\"", nil, ["smallEnd", "smallEnd2"]), ("Arc(\"2nd\", r: 3)", "Arc(\"2nd\"", nil, ["arc2nd", "arc2nd2"]),
            ("Line(\"depth\")", "Line(\"depth\"", nil, ["depth2", "depth3"]), ("Line(\"in\")", "Line(\"in\"", nil, ["in2", "in3"]),
            ("Line(\"été\"); depth", "Line(\"été\"", nil, ["été", "été2"]), ("Line(\"--\")", "Line(\"--\"", nil, ["line", "line2"]),
            ("let all = [Line(\"a\")]", "Line(\"a\"", nil, []), ("Line(\"a\")\n                .reversed()", "Line(\"a\"", nil, []),
        ] as [(String, String, String?, [String])] {
            let side = read(sketch("            \(made)"), [call]).sides[0]
            #expect(side.called == called, "\(made)")
            #expect(side.free == free, "\(made)")
        }
    }

    @Test func aPlaceThatIsntThereHasNothing() {
        let code = sketch("            let a = Line(\"a\")")
        let places: [OutlineRequest.Place] = [
            .init(file: "Plate.swift", line: 99, column: 1), .init(file: "Plate.swift", line: 5, column: 99), .init(file: "Plate.swift", line: 5, column: 14),
            .init(file: "Other.swift", line: 5, column: 25), .init(file: "Plate.swift", line: 0, column: 0),
        ]
        let asked = OutlineRequest(
            module: "plate", code: [.init(path: "Plate.swift", text: code)], sides: places.map { .init(name: "a", kind: "line", at: $0) }, rules: places)
        #expect(readOutline(asked).read == .init(sides: places.map { _ in .init() }, rules: places.map { _ in nil }))
    }

    // MARK: - a rule

    @Test func aRuleGoesAtTheEndOfTheRules() {
        #expect(
            after("a.horizontal", sketch("            let a = Line(\"a\"), b = Line(\"b\")\n\n            a.start == .origin\n"))
                == sketch("            let a = Line(\"a\"), b = Line(\"b\")\n\n            a.start == .origin\n            a.horizontal\n"))
        #expect(
            after(
                "b.parallel(to: a)", sketch("            let a = Line(\"a\")\n            let b = Line(\"b\")  // up"), ["Line(\"a\"", "Line(\"b\""],
                names: ["a", "b"])
                == sketch("            let a = Line(\"a\")\n            let b = Line(\"b\")  // up\n            b.parallel(to: a)"))
    }

    @Test func itGoesOnTheSameLineWhereAllIs() {
        for (code, new) in [
            ("let o = Outline { let a = Line(\"a\"); a.vertical }", "let o = Outline { let a = Line(\"a\"); a.vertical; a.horizontal }"),
            ("let o = Outline { let a = Line(\"a\"); }", "let o = Outline { let a = Line(\"a\"); a.horizontal }"),
            ("let o = Outline { let a = Line(\"a\")}", "let o = Outline { let a = Line(\"a\"); a.horizontal }"),
            // was: inside the comment
            ("let o = Outline { let a = Line(\"a\"); a.vertical /* } */ }", "let o = Outline { let a = Line(\"a\"); a.vertical /* } */; a.horizontal }"),
        ] { #expect(after("a.horizontal", code) == new) }
    }

    @Test func bracesInCommentsAndTextsDontCount() {
        for inside in [
            "            let a = Line(\"a\")\n            /*\n            if x {\n            }\n            }\n            */\n            a.vertical",
            "            let a = Line(\"a\")\n            let t = \"\"\"\n            }\n            \"\"\"\n            a.vertical",
            "            let a = Line(\"a\")  // }\n            let t = \"}\"",
        ] { #expect(after("a.horizontal", sketch(inside)) == sketch(inside + "\n            a.horizontal")) }
    }

    @Test func aSideOnTheLineAfterItsNameKeepsIt() {
        let inside = "            let a =\n                Line(\"a\")\n            a.vertical"
        // was: `let a =` and then `let a2 = Line("a")`.
        #expect(after("a.horizontal", sketch(inside)) == sketch(inside + "\n            a.horizontal"))
    }

    @Test func aSideWithoutANameGetsOneInTheSameEdit() {
        #expect(
            after(
                "smallEnd.horizontal", sketch("            Line(\"small end\")\n            let b = Line(\"b\")"), ["Line(\"small end\""], names: ["smallEnd"])
                == sketch("            let smallEnd = Line(\"small end\")\n            let b = Line(\"b\")\n            smallEnd.horizontal"))
        let two = "let o = Outline { Line(\"up\"); Arc(\"up\") }"
        #expect(
            after("up2.tangent(to: up)", two, ["Line(\"up\"", "Arc(\"up\""], names: ["up", "up2"])
                == "let o = Outline { let up = Line(\"up\"); let up2 = Arc(\"up\"); up2.tangent(to: up) }")
    }

    @Test func aSideInAnIfHasItsRulesThere() {
        let inside = "            let a = Line(\"a\")\n            if isOpen {\n                let b = Line(\"b\")\n            }"
        for (calls, names) in [(["Line(\"a\"", "Line(\"b\""], ["a", "b"]), (["Line(\"b\"", "Line(\"a\""], ["b", "a"])] {
            #expect(
                after("b.parallel(to: a)", sketch(inside), calls, names: names)
                    == sketch(inside.dropLast(13) + "                b.parallel(to: a)\n            }"))
        }
    }

    @Test func whatHasNoClearPlaceIsRefused() {
        let none = "No place found for it in the code"
        #expect(after("a.horizontal", sketch("            let all = [Line(\"a\")]")) == none)
        #expect(after("a.horizontal", "struct Plate {\n    let a = Line(\"a\")\n}") == none)
        #expect(
            after(
                "a.horizontal",
                sketch("            switch way {\n            case .up: let a = Line(\"a\")\n            case .down: let b = Line(\"b\")\n            }"))
                == none)
        let apart = sketch("            if x { let a = Line(\"a\") }\n            if y { let b = Line(\"b\") }")
        #expect(after("a.parallel(to: b)", apart, ["Line(\"a\"", "Line(\"b\""], names: ["a", "b"]) == none)
        #expect(after("a.horizontal", sketch("            let a = Line(\"a\")\n            let b =")) == "Plate.swift has a mistake in it, fix that first")
        #expect(after("b.horizontal", sketch("            let a = Line(\"a\")"), names: ["b"]) == "Not added, the code changed in the meantime")
        #expect(after("a.length == }", sketch("            let a = Line(\"a\")")) == "Not added, the code changed in the meantime")
    }
}
