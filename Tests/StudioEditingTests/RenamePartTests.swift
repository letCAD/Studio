import StudioCore
import Foundation
import Testing
@testable import StudioEditing

@Suite struct RenamePartTests {
    private let cup = "import LetCAD\n\n// A Cup for a cup.\nstruct Cup: Solid {\n\n    let color = \"#ffffff\"\n    let radius, wall: Double\n\n    var body: some Solid { Cylinder(r: radius, h: 10).hollow(wall: wall) }\n}\n"
    private let assembly = "import LetCAD\n\nstruct Case: Assembly {\n    var cup = Cup(radius: 3, wall: 1)\n    var body: some Assembly {\n        cup\n        Cap()\n    }\n}\n"
    private let cap = "import LetCAD\n\nstruct Cap: Solid {\n    var body: some Solid { Box(3) }\n}\n"

    private func ask(_ code: [String: String], part: String = "cup", to: String?, parts: [(String, String?)] = [("cup", "Cup"), ("cap", "Cap")], config: String? = nil, tests: String? = nil) -> RenameAnswer {
        renamePart(RenameRequest(part: part, to: to, module: "box", parts: parts.map { .init(name: $0.0, owner: $0.1) },
                                 code: code.sorted { $0.key < $1.key }.map { .init(path: "Sources/box/\($0.key)", text: $0.value) },
                                 config: config.map { .init(path: "code2cad.json", text: $0) }, tests: tests.map { .init(path: "simulation.json", text: $0) },
                                 taken: ["Box", "Cylinder", "Stack", "Solid", "Assembly"]))
    }

    // the files after it, by their new names; and turned round they must be the ones before
    private func after(_ files: [String: String], _ answer: RenameAnswer) throws -> [String: String] {
        let rename = try #require(answer.rename, "\(answer.problem ?? "no change")")
        var out = files
        for edit in rename.edits {
            let old = (edit.file as NSString).lastPathComponent, new = ((edit.to ?? edit.file) as NSString).lastPathComponent
            let text = try #require(edit.applied(to: files[old]!))
            #expect(edit.reversed.applied(to: text) == files[old])
            #expect(edit.reversed.reversed == edit)
            out[old] = nil
            out[new] = text
        }
        return out
    }

    private func body(_ code: String, to: String = "Shell") throws -> String {
        try after(["Cup.swift": cup, "Other.swift": code], ask(["Cup.swift": cup, "Other.swift": code], to: to))["Other.swift"]!
    }

    @Test func theStructItsUsesAndItsFile() throws {
        let files = ["Cup.swift": cup, "Assembly.swift": assembly, "Cap.swift": cap]
        let answer = ask(files, to: "Shell")
        #expect(try after(files, answer) == ["Shell.swift": cup.replacing("struct Cup", with: "struct Shell"), "Assembly.swift": assembly.replacing("Cup(", with: "Shell("), "Cap.swift": cap])
        #expect(answer.rename?.parts == ["cup": "shell"])
        #expect(answer.rename?.files == ["Cup.swift": "Shell.swift"])
        #expect(answer.rename?.type == ["Cup", "Shell"])
    }

    @Test func labelsBecomeNames() {
        let files = ["Cup.swift": cup, "Cap.swift": cap]
        for (typed, name) in [("Battery cup", "BatteryCup"), ("battery-cup", "BatteryCup"), (" shell ", "Shell"), ("USBCover", "USBCover"), ("Cup 2", "Cup2"), ("studio", "Studio")] {
            #expect(ask(files, to: typed).name == name)
        }
        #expect(ask(files, to: nil).name == "Cup")
        #expect(ask(files, to: "cup") == RenameAnswer(name: "Cup"))
        let usb = ["USBCover.swift": cup.replacing("Cup", with: "USBCover")]
        #expect(ask(usb, part: "usb-cover", to: nil, parts: [("usb-cover", "USBCover")]).name == "USBCover")
        #expect(["PhoneStand", "HTMLCup", "D20", "My_Cup"].map(partName(ofType:)) == ["phone-stand", "html-cup", "d20", "my_cup"])
    }

    @Test func whatIsRefused() {
        let files = ["Cup.swift": cup, "Cap.swift": cap, "Assembly.swift": assembly]
        for typed in ["", "  ", "2cup", "Cup!", "a/b", "Self", "Any", "Box", "stack", "Double", "Model", "StudioServer", "Cap", "cap", "Case", "Layer", "\"", "Cup\nCap"] {
            let answer = ask(files, to: typed)
            #expect(answer.problem != nil && answer.rename == nil, "\(typed)")
        }
        #expect(ask(files.merging(["shell.swift": "import LetCAD\n"]) { a, _ in a }, to: "Shell").problem == "There is already a Shell.swift")
        #expect(ask(files.merging(["Broken.swift": "struct {"]) { a, _ in a }, to: "Shell").problem?.contains("Broken.swift") == true)
        // letCAD's own, one inside another type, and one named elsewhere
        #expect(ask(files, part: "washer", to: "Shell", parts: [("washer", "Washer")]).problem?.contains(".part(") == true)
        #expect(ask(["A.swift": "struct A { struct Cup {} }"], to: "Shell").problem?.contains("inside another type") == true)
        #expect(ask(files, part: "housing", to: "Shell", parts: [("housing", nil)]).problem != nil)
    }

    @Test func everyWayToUseAType() throws {
        let code = "extension Cup { static let one = Cup(radius: 1, wall: 1) }\nlet all: [Cup] = [Cup](), some: Cup? = nil, by: [String: Cup] = [:]\nfunc f(_ a: Cup = .one, b: box.Cup) -> some Collection<Cup> { [box.Cup.one, `Cup`.one] }\nlet path = \\Cup.radius, text = \"Cup \\(Cup.one.radius)\", type = Cup.self\n#if DEBUG\nlet x = Cup.one\n#endif\n"
        #expect(try body(code) == code.replacing("Cup", with: "Shell").replacing("\"Shell ", with: "\"Cup "))
    }

    @Test func otherThingsOfTheSameNameStay() throws {
        for code in ["enum Kind { case Cup }\nlet k: Kind = .Cup, l = Kind.Cup\n",
                     "struct Rack { var Cup = 3; func f() -> Int { Cup + 1 } }\nextension Rack { var g: Int { Cup } }\nlet r = Rack().Cup\n",
                     "struct Rack { struct Cup {}; var one = Cup(); var two: Cup { Cup() } }\nlet r = Rack.Cup()\n",
                     "func f(Cup: Int) -> Int { Cup }\nlet x = f(Cup: 3)\n",
                     "func f() -> Int { let Cup = 3; return Cup + { Cup }() }\n",
                     "func f<Cup>(_ a: Cup) -> Cup { a }\n",
                     "// Cup is a cup\n/// ``Cup``\n/* Cup */\nlet text = \"Cup\", more = \"\"\"\n    Cup\n    \"\"\"\n"] {
            #expect(try body(code) == code)
        }
        // beside one of them, the struct itself is still meant
        #expect(try body("struct Rack { struct Cup {}; var one = Cup() }\nlet c = Cup(radius: 1, wall: 1)\nfunc f(Cup: Cup) { _ = Cup }\n")
            == "struct Rack { struct Cup {}; var one = Cup() }\nlet c = Shell(radius: 1, wall: 1)\nfunc f(Cup: Shell) { _ = Cup }\n")
    }

    @Test func marksInComments() throws {
        let code = "// requirement: wall(cup, cap)\nlet wall = 1.0\n// code2cad: requirement gap(battery / cup, cup-2) Fit: Room for a cup\nlet room = 0.4\n// color: cup, lid_*\nlet paint = \"#112233\"\nstruct S {\n    // 1...5 Cup: Wall\n    var a = 2.0\n    var b = 2.0  // 1...5 Cup: Other\n}\n// color cup and wall(cup) in prose\n// requirement: cup\nlet cupSize = 3.0\n"
        #expect(try body(code) == code.replacing("wall(cup, cap)", with: "wall(shell, cap)").replacing("battery / cup, cup-2", with: "battery / shell, shell-2").replacing("color: cup,", with: "color: shell,").replacing("Cup: ", with: "Shell: "))
    }

    @Test func theConfigKeepsItsLayout() throws {
        let config = "{\n  \"title\": \"Cup\",   \"model\": \"Case\",\n  \"groups\": [\"Cup\",\"Cap\"],\n  \"layers\": [ { \"label\": \"Cup\", \"color\": \"#fff\", \"parts\": [\"cup\"], \"code\": [\"Cup.swift\", \"struct Cup\"] }, {\"label\": \"All\", \"color\": \"#fff\", \"parts\": [\"cu*\", \"cap\"]} ],\n  \"parts\": [{ \"match\": \"cup\", \"explode\": [0, 0, 30] }, { \"match\": \"cup-2\" }, { \"match\": \"cupboard\" }],\n  \"clearance\": { \"touching\": [\"cup / cap\", \"cap/cup\"], \"pressed\": [\"*\"], \"skip\": [\"cup\"] }\n}\n"
        let files = ["Cup.swift": cup, "Assembly.swift": assembly, "Cap.swift": cap, "code2cad.json": config]
        var code = files
        code["code2cad.json"] = nil
        let answer = ask(code, to: "Shell", config: config)
        var wanted = config
        for (a, b) in [("[\"Cup\",", "[\"Shell\","), ("\"label\": \"Cup\"", "\"label\": \"Shell\""), ("[\"cup\"], \"code\": [\"Cup.swift\", \"struct Cup\"]", "[\"shell\"], \"code\": [\"Shell.swift\", \"struct Shell\"]"),
                       ("\"match\": \"cup\"", "\"match\": \"shell\""), ("\"cup-2\"", "\"shell-2\""), ("cup / cap", "shell / cap"), ("cap/cup", "cap/shell"), ("\"skip\": [\"cup\"]", "\"skip\": [\"shell\"]")] {
            #expect(wanted.contains(a))
            wanted = wanted.replacing(a, with: b)
        }
        #expect(try after(files, answer)["code2cad.json"] == wanted)
        #expect(answer.rename?.notes == ["“cu*” in code2cad.json no longer matches it"])
    }

    @Test func theTests() throws {
        let tests = "{\n  \"materials\" : { \"cup\" : { \"name\" : \"cup\", \"poisson\" : 0.3, \"stiffness\" : 2000 } },\n  \"tests\" : [ { \"clear\" : \"cap\", \"held\" : [], \"id\" : \"cup\", \"name\" : \"cup\", \"part\" : \"cup\", \"presses\" : [], \"supports\" : { \"cup\" : \"glued\" } },\n { \"id\" : \"b\", \"name\" : \"b\", \"part\" : \"cap\", \"clear\" : \"cup\" } ]\n}\n"
        let files = ["Cup.swift": cup, "simulation.json": tests]
        let changed = try after(files, ask(["Cup.swift": cup], to: "Shell", tests: tests))["simulation.json"]
        #expect(changed == tests.replacing("{ \"cup\" :", with: "{ \"shell\" :").replacing("\"part\" : \"cup\"", with: "\"part\" : \"shell\"").replacing("\"clear\" : \"cup\"", with: "\"clear\" : \"shell\""))
        #expect(ask(["Cup.swift": cup], to: "Shell", tests: "{\"materials\": {\"cup\": 1, \"shell\": 2}, \"tests\": []}").problem == "simulation.json already has a shell")
    }

    @Test func usedTwice() throws {
        let answer = ask(["Cup.swift": cup], part: "cup-2", to: "Shell", parts: [("cup", "Cup"), ("cup-2", "Cup")])
        #expect(answer.rename?.parts == ["cup": "shell", "cup-2": "shell-2"])
    }

    @Test func aNameInAText() throws {
        let code = "import LetCAD\nstruct Case: Assembly { var body: some Assembly { Box(3).ghost(\"mount screws\")\n Cup(radius: 1, wall: 1).part(\"outer\") } }\n"
        let parts: [(String, String?)] = [("mount screws", "Box"), ("outer", "Cup")]
        let config = "{ \"clearance\": { \"touching\": [\"outer / mount screws\"] } }"
        let files = ["A.swift": code, "Cup.swift": cup], answer = ask(files, part: "mount screws", to: "Rail bolts", parts: parts, config: config)
        #expect(try after(files.merging(["code2cad.json": config]) { a, _ in a }, answer) == ["A.swift": code.replacing("mount screws", with: "rail bolts"), "Cup.swift": cup, "code2cad.json": config.replacing("mount screws", with: "rail bolts")])
        // the struct keeps its name, as the part has its own
        #expect(ask(files, part: "outer", to: "Inner", parts: parts).rename?.type == nil)
        #expect(ask(files, part: "outer", to: "Mount screws", parts: parts).rename?.parts == ["outer": "mount-screws"])
        #expect(ask(["A.swift": code + "let only = [\"outer\"]\n"], part: "outer", to: "Inner", parts: parts).problem?.contains("several places") == true)
    }

    @Test func theModelStaysTheSame() throws {
        // found by its name alone, or by code2cad.json's
        let model = "import LetCAD\nstruct Model: Solid { var body: some Solid { Cap() } }\n"
        #expect(ask(["Model.swift": model, "Cap.swift": cap], part: "model", to: "Shell", parts: [("model", "Model")]).problem?.contains("Studio finds the model") == true)
        let config = "{\"model\": \"Cup\"}"
        #expect(try after(["Cup.swift": cup, "Cap.swift": cap, "code2cad.json": config], ask(["Cup.swift": cup, "Cap.swift": cap], to: "Shell", config: config))["code2cad.json"] == "{\"model\": \"Shell\"}")
    }

    @Test func accentsAndWindowsLines() throws {
        let code = "// é 🎉\r\nlet é = \"🎉\", c = Cup.one  // Cup\r\n"
        #expect(try body(code, to: "Étui") == code.replacing("= Cup", with: "= Étui"))
    }
}
