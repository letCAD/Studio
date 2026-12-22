import Testing
@testable import Code2CADCore

private let library = SwiftColors.library(["""
    public protocol Solid { associatedtype Body: Solid; var body: Body { get } }
    public struct Circle: Outlined { public init(d: Double) {}; var hidden: Int { 0 } }
    public struct Rectangle { public init(_ x: Double, _ y: Double) {} }
    public struct Outline { public static func regular(_ sides: Int, acrossFlats: Double) -> Outline { Outline() } }
    public enum Side { case top, bottom, left, right }
    public extension Solid {
        func adding(@SolidBuilder _ content: () -> [Solid]) -> Solid { self }
        func extruded(h: Double, both: Bool = false) -> Solid { self }
        func offset(x: Double = 0, by: Double = 0) -> Solid { self }
        func cut(onFace: Side, depth: Double) -> Solid { self }
    }
    public struct Text { public init(_ text: String, size: Double) {} }
    """])

// each coloured piece of the code with its kind, as "Circle project"
private func pieces(_ code: String, _ names: SwiftColors.Names = library) -> [String] {
    let units = Array(code.utf16)
    return SwiftColors.spans(code, names: names).map { "\(String(decoding: units[$0.at..<$0.at + $0.length], as: UTF16.self)) \($0.kind.rawValue)" }
}
private func kinds(_ word: String, _ code: String) -> [String] {
    pieces(code).filter { $0.hasPrefix(word + " ") }.map { String($0.dropFirst(word.utf16.count + 1)) }
}

@Suite struct SwiftColorsTests {
    let wrench = """
        struct Wrench: Solid {
            var size = 10 // 7, 8
            var body: some Solid {
                let openEnd = Circle(d: size * 2.3)
                let jaw = openEnd.adding { Rectangle(size * 2, size) }  // the way in

                Rectangle(size, 5)
                    .adding { openEnd; jaw }
                    .extruded(h: size, both: true)
                    .cut(onFace: .top, depth: 0.6) { Text("\\(Int(size)) mm", size: size) }
            }
        }
        """

    @Test func namesAreColouredByWhatTheyReferTo() {
        #expect(kinds("Wrench", wrench) == ["declaredType"])
        #expect(kinds("body", wrench) == ["declaredName"])
        #expect(kinds("Solid", wrench) == ["project", "project"])
        #expect(kinds("size", wrench) == ["declaredName"] + Array(repeating: "project", count: 8))
        for name in ["Circle", "adding", "extruded", "h", "both", "onFace", "top", "Text"] { #expect(Set(kinds(name, wrench)) == ["project"], "\(name)") }
        #expect(kinds("Int", wrench) == ["system"])
        #expect(kinds("some", wrench) == ["keyword"])
    }

    @Test func localVariablesArePlain() {
        #expect(kinds("openEnd", wrench).isEmpty)
        #expect(kinds("jaw", wrench).isEmpty)
        // only from the line after, and in their own block
        let shadow = "struct A {\n var w = 1\n var a: Int {\n  let w = w * 2\n  return w\n }\n var b: Int { w }\n}"
        #expect(kinds("w", shadow) == ["declaredName", "project", "project"])
        let loop = "struct A {\n var i = 1\n var a: Int {\n  for i in 0..<3 { print(i) }\n  if let i = i, i > 2 { print(i) }\n  return i\n }\n}"
        #expect(kinds("i", loop) == ["declaredName", "project", "project"])
        let closure = "struct A {\n var x = 1\n var a: [Int] { [1].map { x in x * 2 } + [x] }\n}"
        #expect(kinds("x", closure) == ["declaredName", "project"])
    }

    @Test func functionsAndEnumsDeclareTheirNames() {
        let code = "struct A {\n enum Size { case small, large(d: Double) }\n func hole(at x: Double, d: Double = 3) -> Double { x + d }\n var a = hole(at: 1, d: 2)\n}"
        #expect(kinds("small", code) == ["declaredName"])
        #expect(kinds("large", code) == ["declaredName"])
        #expect(kinds("hole", code) == ["declaredName", "project"])
        #expect(kinds("at", code) == ["declaredName", "project"])
        #expect(kinds("x", code).isEmpty)
        #expect(kinds("d", code) == ["declaredName", "declaredName", "project"])
        #expect(kinds("Double", code) == Array(repeating: "system", count: 4))
        #expect(kinds("b", "struct A { let a = 1, b = 2 }") == ["declaredName"])
    }

    @Test func stringsCommentsAndNumbers() {
        #expect(pieces(#"let a = "x \(1 + b("y")) z" // 3 "q""#) == ["let keyword", "a declaredName", "\"x  string", "1 number", "\"y\" string", " z\" string", "// 3 \"q\" comment"])
        #expect(pieces("/* a /* b */ c */ 1") == ["/* a /* b */ c */ comment", "1 number"])
        #expect(pieces("\"\"\"\n\"a\" let\n\"\"\"\n1.5") == ["\"\"\"\n\"a\" let\n\"\"\" string", "1.5 number"])
        #expect(pieces(##"#"a\(1)\#(2)"#"##) == [##"#"a\(1) string"##, "2 number", ##""# string"##])
        #expect(pieces("\"not closed\n1") == ["\"not closed string", "1 number"])
        #expect(pieces("0...1.5") == ["0 number", "1.5 number"])
        #expect(pieces("p.0 $0.1 0xff 1e-3 1_000") == ["0xff number", "1e-3 number", "1_000 number"])
        #expect(pieces("\"é😀\" 1") == ["\"é😀\" string", "1 number"])
    }

    @Test func keywordsCanBeNames() {
        #expect(kinds("in", "Circle(in: 2)") == ["project"])
        #expect(kinds("open", "let a = open") == [])
        #expect(kinds("open", "open class A {}") == ["keyword"])
        #expect(kinds("init", "Circle.init(d: 2)") == ["keyword"])
        #expect(kinds("LetCAD", "import LetCAD") == [])
    }

    @Test func aLibraryGivesItsPublicNames() {
        #expect(library.globals.isSuperset(of: ["Circle", "Solid", "Side"]))
        #expect(library.members.isSuperset(of: ["regular", "top", "right", "adding", "body"]))
        #expect(!library.members.contains("hidden"))
    }

    @Test func whatIsntKnownIsAnotherPackages() {
        #expect(kinds("Shape", "let a = Shape.box(1)") == ["project"])
        #expect(kinds("box", "let a = Shape.box(1)") == ["project"])
        #expect(kinds("squareRoot", "let a = 2.0.squareRoot()") == ["system"])
        #expect(kinds("typo", "let a = typo").isEmpty)
    }

    // every start of the code, as when it is typed: no crash, and spans in order that don't overlap
    @Test func unfinishedCodeIsColouredToo() {
        let tricky = wrench + "\nlet s = \"\"\"\na \\(b { c in \"d\" }) /* \"\"\"; let r = #\"\\#(1)\"#; func f<T>(_ a: T = .init(), b c: [Int: (Int)]) {} <#x#> `in` @a #if"
        for end in tricky.indices {
            let text = String(tricky[..<end])
            var last = 0
            for span in SwiftColors.spans(text, names: library) {
                #expect(span.at >= last && span.length > 0)
                last = span.at + span.length
            }
            #expect(last <= text.utf16.count)
        }
    }
}
