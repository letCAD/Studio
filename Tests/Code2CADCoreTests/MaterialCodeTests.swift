import Testing
@testable import Code2CADCore

@Suite struct MaterialCodeTests {
    private func edited(_ text: String, owner: String?, now: PartMaterial? = nil, to code: String = "petg") -> String? {
        guard let edit = MaterialCode.edit(["A.swift": text], owner: owner, now: now, to: code) else { return nil }
        var lines = text.components(separatedBy: "\n")
        #expect(Array(lines[edit.at..<edit.at + edit.remove.count]) == edit.remove)
        lines.replaceSubrange(edit.at..<edit.at + edit.remove.count, with: edit.insert)
        return lines.joined(separator: "\n")
    }
    private func made(owner: String? = nil, line: Int? = nil, column: Int? = nil) -> PartMaterial {
        PartMaterial(name: "PLA", stiffness: 3000, strength: 50, poisson: 0.35, code: "pla", owner: owner, file: line == nil ? nil : "A.swift", line: line, column: column)
    }

    @Test func aMaterialGoesUnderTheColour() {
        let lid = "import LetCAD\n\nstruct Box1: Solid {\n    var body: some Solid { Box(1) }\n}\n\nstruct Box: Solid {\n\n    let color = \"#e8994a\"\n    var side = 3\n\n    var body: some Solid {\n        let color = 3\n    }\n}\n"
        #expect(edited(lid, owner: "Box") == lid.replacing("    let color = \"#e8994a\"\n", with: "    let color = \"#e8994a\"\n    let material = Material.petg\n"))
    }

    @Test func withoutAColourItIsTheFirstLine() {
        #expect(edited("struct Lid: Solid {\n    var a = 1\n}", owner: "Lid") == "struct Lid: Solid {\n    let material = Material.petg\n    var a = 1\n}")
        #expect(edited("struct Lid: Solid {\n\n    var a = 1\n}", owner: "Lid") == "struct Lid: Solid {\n\n    let material = Material.petg\n\n    var a = 1\n}")
        #expect(edited("import OCCTSwift\nimport LetCAD\nstruct Lid<T: Solid>: Solid\n{\n  var a = \"}\" // }\n}", owner: "Lid") == "import OCCTSwift\nimport LetCAD\nstruct Lid<T: Solid>: Solid\n{\n  let material = LetCAD.Material.petg\n  var a = \"}\" // }\n}")
    }

    @Test func theOneInTheCodeIsChanged() {
        let lid = "struct Lid: Solid {\n    var material: Material = .pla  // for now\n    var a = 1\n}"
        #expect(edited(lid, owner: "Lid", now: made(owner: "Lid"), to: "custom(stiffness: 2000)") == lid.replacing(".pla  //", with: "Material.custom(stiffness: 2000)  //"))
        let call = "    Cell().material(.custom(\"A (b\", stiffness: 5)).ghost()"
        #expect(edited(call, owner: "Cell", now: made(line: 1, column: 20)) == "    Cell().material(.petg).ghost()")
    }

    @Test func whatCantBeReadIsLeftAlone() {
        #expect(edited("struct Lid: Solid {\n    var a = 1\n}", owner: nil) == nil)
        #expect(edited("struct Lid: Solid {\n    var a = 1\n}", owner: "Cup") == nil)
        #expect(edited("struct Lid: Solid {\n    var material: Material { a ? .pla : .abs }\n}", owner: "Lid", now: made(owner: "Lid")) == nil)
        #expect(edited("Cell()\n  .material(\n .pla)", owner: "Cell", now: made(line: 1, column: 5)) == nil)
    }
}
