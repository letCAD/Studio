import StudioCore
import Foundation
import Testing
@testable import StudioEditing

@Suite struct DeletePartTests {
    private let assembly = "import LetCAD\n\nstruct Case: Assembly {\n\n    var battery = Battery()\n\n    var body: some Assembly {\n        battery.offset(z: 2).ghost()  // bought\n        Cup(radius: battery.radius)\n        Cap()\n            .offset(z: 3)\n    }\n}\n"
    private let cup = "import LetCAD\n\nstruct Cup: Solid {\n    let radius: Double\n    var body: some Solid { Cylinder(r: radius, h: 10) }\n}\n"
    private let cap = "import LetCAD\n\n// The lid.\nstruct Cap: Solid {\n    var body: some Solid { Box(3) }\n}\n\nextension Cap { var x: Double { 1 } }\n"
    private let battery = "import LetCAD\n\nstruct Battery: Solid {\n    var radius = 4.0\n    var body: some Solid { Cylinder(r: radius, h: 9) }\n}\n"
    private let needs = "// requirement: wall(cup, cap)\nlet thinnest = 1.0\n// requirement: gap(battery / cap)\nlet room = 0.4\n// requirement: gap(cup / cap)\nlet gap = 0.2\n\nlet half = gap / 2\n"
    private let config = "{\n  \"parts\": [{ \"match\": \"cap\", \"explode\": [0, 0, 30] }, { \"match\": \"cup\" }],\n  \"clearance\": { \"touching\": [\"cup / cap\", \"battery / cup\"] }\n}\n"
    private var files: [String: String] { ["Assembly.swift": assembly, "Cup.swift": cup, "Cap.swift": cap, "Battery.swift": battery, "Needs.swift": needs, "code2cad.json": config] }

    private func ask(_ files: [String: String], _ part: String, _ parts: [String: String] = ["cup": "Cup", "cap": "Cap", "battery": "Battery"], ghosts: Set<String> = ["battery"]) -> DeleteAnswer {
        deletePart(DeleteRequest(part: part, module: "box", parts: parts.sorted { $0.key < $1.key }.map { .init(name: $0.key, owner: $0.value) }, printed: parts.keys.filter { !ghosts.contains($0) },
                                 code: files.filter { $0.key.hasSuffix("swift") }.sorted { $0.key < $1.key }.map { .init(path: $0.key, text: $0.value) },
                                 config: files["code2cad.json"].map { .init(path: "code2cad.json", text: $0) }, tests: files["simulation.json"].map { .init(path: "simulation.json", text: $0) }))
    }

    // done and undone on a disk: the files must be the same bytes again
    private func after(_ files: [String: String], _ answer: DeleteAnswer) throws -> [String: String] {
        let edits = try #require(answer.deleted, "\(answer.problem ?? "")").edits
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, text) in files { try Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
        func read() throws -> [String: String] {
            Dictionary(uniqueKeysWithValues: try FileManager.default.contentsOfDirectory(atPath: folder.path).map { ($0, String(decoding: try Data(contentsOf: folder.appendingPathComponent($0)), as: UTF8.self)) })
        }
        try apply(edits, in: folder)
        let done = try read()
        try apply(edits.map(\.reversed), in: folder)
        #expect(try read() == files)
        try apply(edits, in: folder)
        #expect(try read() == done)
        return done
    }

    @Test func everythingOfItGoesAndComesBack() throws {
        let done = try after(files, ask(files, "cap"))
        #expect(done["Cap.swift"] == nil)
        #expect(done["Assembly.swift"] == assembly.replacing("        Cap()\n            .offset(z: 3)\n", with: ""))
        #expect(done["Needs.swift"] == "// requirement: wall(cup)\nlet thinnest = 1.0\nlet gap = 0.2\n\nlet half = gap / 2\n")
        #expect(done["code2cad.json"] == "{\n  \"parts\": [{ \"match\": \"cup\" }],\n  \"clearance\": { \"touching\": [\"battery / cup\"] }\n}\n")
        #expect(done["Cup.swift"] == cup)
    }

    @Test func refusedWhileItIsUsed() throws {
        let answer = ask(files, "battery")
        #expect(answer.deleted == nil)
        #expect(answer.place == .init(file: "Assembly.swift", line: 9))
        // then without that use
        var free = files
        free["Assembly.swift"] = assembly.replacing("battery.radius", with: "4")
        let done = try after(free, ask(free, "battery"))
        #expect(done["Assembly.swift"] == "import LetCAD\n\nstruct Case: Assembly {\n\n    var body: some Assembly {\n        Cup(radius: 4)\n        Cap()\n            .offset(z: 3)\n    }\n}\n")
        // as a tool, in another part, by a static member, in a function
        for code in ["struct Cup: Solid { var body: some Solid { Box(3).subtracting { Cap() } } }", "let h = Cap.height", "func f(_ cap: Cap) {}", "struct Holder { let size = Cap().x }", "struct Holder { var size: Double { Cap().x } }", "func g() -> Double { Cap().x }"] {
            var other = files
            other["Other.swift"] = code
            if code.contains("Cup") { other["Cup.swift"] = nil }
            #expect(ask(other, "cap").place?.file == "Other.swift", "\(code)")
        }
        var tool = files
        tool["Assembly.swift"] = assembly.replacing("battery.radius)", with: "3).subtracting { Cap() }")
        #expect(ask(tool, "cap").place?.file == "Assembly.swift")
    }

    @Test func containers() throws {
        let box = "import LetCAD\n\nstruct Container: Solid {\n    @PartsBuilder var content: Parts\n    var body: some Solid { content }\n}\n"
        let cube = "import LetCAD\n\nstruct Cube: Solid {\n    var body: some Solid { Box(3) }\n}\n"
        let own = "import LetCAD\n\nstruct InBox: Assembly {\n    var body: some Assembly {\n        Container {\n            Cube()\n        }\n        .color(\"#ffffff\")\n        .offset(x: 5)\n    }\n}\n"
        let files = ["Assembly.swift": own, "Container.swift": box, "Cube.swift": cube], parts = ["container": "Container", "cube": "Cube"]
        #expect(try after(files, ask(files, "cube", parts))["Assembly.swift"] == own.replacing("            Cube()\n", with: ""))
        let out = try after(files, ask(files, "container", parts))
        #expect(out["Assembly.swift"] == "import LetCAD\n\nstruct InBox: Assembly {\n    var body: some Assembly {\n        Cube().offset(x: 5)\n    }\n}\n")
        #expect(out["Container.swift"] == nil)
        // now it's the last one, and an empty assembly isn't built
        #expect(ask(out, "cube", ["cube": "Cube"]).problem?.contains("only part") == true)
    }

    @Test func onlyTheStructInASharedFile() throws {
        let shared = "import LetCAD\n\n// For two.\nlet w = 2.0\n\n// The lid.\nstruct Cap: Solid {\n    var body: some Solid { Box(w) }\n}\n\nstruct Cup: Solid {\n    var body: some Solid { Box(w) }\n}\n"
        let own = "import LetCAD\nstruct Both: Assembly {\n    var body: some Assembly { Cap().offset(x: 3); Cup() }\n}\n"
        let files = ["Assembly.swift": own, "Parts.swift": shared]
        let done = try after(files, ask(files, "cap", ["cap": "Cap", "cup": "Cup"]))
        #expect(done["Parts.swift"] == "import LetCAD\n\n// For two.\nlet w = 2.0\n\nstruct Cup: Solid {\n    var body: some Solid { Box(w) }\n}\n")
        #expect(done["Assembly.swift"]?.contains("{ Cup() }") == true, "\(done["Assembly.swift"]!)")
    }

    private func refer(_ files: [String: String], _ part: String, ghosts: Set<String> = ["battery"], _ parts: [String: String] = ["cup": "Cup", "cap": "Cap", "battery": "Battery"]) -> ReferenceAnswer {
        referencePart(DeleteRequest(part: part, module: "box", parts: parts.map { .init(name: $0.key, owner: $0.value) }, printed: parts.keys.filter { !ghosts.contains($0) },
                                    code: files.filter { $0.key.hasSuffix("swift") }.sorted { $0.key < $1.key }.map { .init(path: $0.key, text: $0.value) }, config: nil, tests: nil))
    }

    @Test func referenceAndBack() throws {
        let made = try #require(refer(files, "battery").changed)
        let after = try #require(made.edits.first?.applied(to: assembly))
        #expect(after == assembly.replacing(".ghost()  // bought", with: "  // bought"))
        #expect(made.edits.first?.reversed.applied(to: after) == assembly)
        var other = files
        other["Assembly.swift"] = after
        #expect(refer(other, "battery", ghosts: []).changed?.edits.first?.applied(to: after) == assembly)

        let cap = try #require(refer(files, "cap").changed)
        #expect(cap.edits.first?.applied(to: assembly) == assembly.replacing(".offset(z: 3)", with: ".offset(z: 3).ghost()"))
        #expect(cap.isReference && cap.notes.count == 1 && cap.place == .init(file: "Assembly.swift", line: 10))
    }

    @Test func notAReference() {
        func problem(_ line: String, _ part: String = "cap", ghosts: Set<String> = ["battery"]) -> String {
            var other = files
            other["Assembly.swift"] = assembly.replacing("        Cap()\n            .offset(z: 3)\n", with: "        \(line)\n")
            return refer(other, part, ghosts: ghosts).problem ?? "none"
        }
        #expect(problem("Cap().ghost(\"lid\")", ghosts: ["battery", "cap"]).contains("name or a colour"))
        #expect(problem("Cap().part(\"lid\")").contains(".part"))
        #expect(problem("Group { Cap() }").contains("inside Group"))
        #expect(problem("Cap()", ghosts: ["battery", "cup"]).contains("only part you make"))
        #expect(problem("Cap()", ghosts: ["battery", "cap"]).contains("isn't on its line"))
    }

    // two pegs of one struct: only the one that is asked for changes
    private func pegs(_ lines: String...) -> [String: String] {
        ["Assembly.swift": "import LetCAD\n\nstruct Case: Assembly {\n    var body: some Assembly {\n\(lines.map { "        \($0)\n" }.joined())    }\n}\n",
         "Peg.swift": "import LetCAD\n\nstruct Peg: Solid {\n    var body: some Solid { Box(3) }\n}\n", "Cap.swift": cap,
         "Container.swift": "import LetCAD\n\nstruct Container: Solid {\n    @PartsBuilder var content: Parts\n    var body: some Solid { content }\n}\n"]
    }
    private let two = ["cap": "Cap", "peg": "Peg", "peg-2": "Peg"]

    @Test func deletesOneOfTwo() throws {
        let boxed = pegs("Container {", "    Peg()", "    Peg().offset(x: 5)", "}", "Cap()"), parts = two.merging(["container": "Container"]) { a, _ in a }
        #expect(try after(boxed, ask(boxed, "peg-2", parts, ghosts: [])) == pegs("Container {", "    Peg()", "}", "Cap()"))
        #expect(try after(boxed, ask(boxed, "peg", parts, ghosts: [])) == pegs("Container {", "    Peg().offset(x: 5)", "}", "Cap()"))
        let shown = pegs("Peg()", "Peg().offset(x: 5).ghost(\"peg-2\")", "Cap()")
        #expect(try after(shown, ask(shown, "peg-2", two, ghosts: ["peg-2"])) == pegs("Peg()", "Cap()"))
        // it can't tell which, so none goes
        let looped = pegs("Peg()", "for i in 1...2 { Peg().offset(x: Double(i)) }", "Cap()")
        #expect(ask(looped, "peg", two.merging(["peg-3": "Peg"]) { a, _ in a }, ghosts: []).problem?.contains("several places") == true)
    }

    @Test func refersToOneOfTwo() throws {
        func changed(_ part: String, _ ghosts: Set<String>, _ lines: String...) throws -> String? {
            let files = pegs(lines[0], lines[1], "Cap()"), answer = refer(files, part, ghosts: ghosts, two)
            return try #require(answer.changed, "\(answer.problem ?? "")").edits.first?.applied(to: files["Assembly.swift"]!)
        }
        func code(_ lines: String...) -> String? { pegs(lines[0], lines[1], "Cap()")["Assembly.swift"] }
        #expect(try changed("peg", [], "Peg()", "Peg().offset(x: 5)") == code("Peg().ghost()", "Peg().offset(x: 5)"))
        // with its name, as references without one are all the same part
        #expect(try changed("peg-2", [], "Peg()", "Peg().offset(x: 5)") == code("Peg()", "Peg().offset(x: 5).ghost(\"peg-2\")"))
        #expect(try changed("peg-2", ["peg-2"], "Peg()", "Peg().offset(x: 5).ghost(\"peg-2\")") == code("Peg()", "Peg().offset(x: 5)"))
        #expect(try changed("peg", ["peg", "peg-2"], "Peg().ghost()", "Peg().ghost(\"peg-2\")") == code("Peg()", "Peg().ghost(\"peg-2\")"))
    }
}
