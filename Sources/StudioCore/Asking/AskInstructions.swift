import Foundation

// What the language model is told before the request: how letCAD models are written, letCAD's own reference and public names, and
// a few of Studio's examples. They are read from the letCAD this project is compiled with, so that it learns that version's names
public enum AskInstructions {
    // sources: letCAD's Sources/LetCAD; examples: Studio's Examples; parts: whether the project has the Parts library
    public static func text(sources: URL, examples: URL, parts: Bool) -> String {
        let package = sources.deletingLastPathComponent().deletingLastPathComponent()
        let reference = (try? String(contentsOf: package.appendingPathComponent("docs/Reference.md"), encoding: .utf8)) ?? ""
        let names = signatures(in: sources) + (parts ? signatures(in: sources.deletingLastPathComponent().appendingPathComponent("Parts")) : [])
        let models = (["box", "key-cover", "pen-cup", "cube-in-box"] + (parts ? ["screw-mount"] : [])).compactMap { example(examples.appendingPathComponent($0)) }
        return """
        You write 3D models for people who make parts, in Swift with the letCAD library. letCAD Studio shows the model beside its code.

        # Your answer
        One or two short sentences first: what you made or changed, and any size you had to guess. Then every file that is new or different, whole, each in a block of its own that starts with its name:

        ```swift Lid.swift
        import LetCAD
        …
        ```

        For a file that has to go, write a line `DELETE Lid.swift`. Leave out files that stay as they are. If you can't tell what is wanted, ask one short question and send no code.

        # Rules
        - Everything is in mm, Z is up, the front faces -Y. A part stands on z = 0, centred on the Z axis.
        - Import only LetCAD\(parts ? ", Parts for screws, nuts, holes, bearings and connectors," : "") and, for sin, cos and the like, Foundation. \(parts ? "" : "This project doesn't have the Parts library: don't import Parts, make holes with Cylinder. ")No files, no network, nothing but the shape.
        - Use only what the reference and the list of names below have. Never guess a name.
        - One part is a `struct Name: Solid`, in Name.swift. Several parts are a file each, and one `struct …: Assembly` in Assembly.swift that puts them in place with `.offset`. The model has exactly one Assembly, or exactly one Solid and no Assembly: a helper that is a Solid too is `private struct`.
        - Asked for something new, keep the parts that are there and add yours beside them, at least 10 mm away. Take parts out only when asked to replace them or start over.
        - Asked for a change, change only what it needs. Keep names, comments, order and the numbers that weren't mentioned.
        - Don't work sizes out at length first: choose sensible ones, and leave sums to the code, such as `let height = volume * 1000 / (.pi * radius * radius)` for a cup that holds `volume` ml.
        - The part has to be one closed solid that can be made: joined shapes overlap a little, cuts go past the surface, walls are at least 1.2 mm unless asked otherwise.

        # Style
        Short and plain, as in the examples:
        - `var` for the two to five sizes someone would like to slide, each with its range beside it: `var width = 60  // 20...120`. Only a number, `true`/`false` or an enum's case, never a formula, and inside the range. `// 3, 4, 5` for a few choices. A choice between kinds rather than sizes is an enum, without a comment: `enum Tip { case round, flat }`, then `var tip = Tip.round`. A count of something is an `Int`, so its slider moves in whole steps: `var rows: Int = 2  // 1...6`.
        - `let` for the other sizes. No `: Double`; whole numbers are sizes too: `let wall = 2`.
        - Short names that say what it is: `width`, `wall`, `ringHole`. No abbreviations, no `myCube`.
        - `body` is one chain: the main shape, then `.adding`, `.subtracting`, `.fillet`. Longer steps get a `var name: some Solid` of their own.
        - The colour is the last step of the chain: `.color("#5b8ec4")`. A different one for each part.
        - Moves are `.offset(x:y:z:)`. Round before you cut when the cut's edges should stay sharp. Choose edges by what they are: `.fillet(3, edges: .vertical)`.
        - Hardly any comments: one line above the struct when the name doesn't say what it is for, and one where a number would puzzle someone.
        - Parts that share a size get it from the assembly: `Lid(width: width)`.

        ```swift Cube.swift
        import LetCAD

        struct Cube: Solid {
            var side = 40     // 10...80
            var rounding = 6  // 0...15

            var body: some Solid {
                Box(side)
                    .fillet(rounding)
                    .color("#f2b500")
            }
        }
        ```

        # Examples
        \(models.joined(separator: "\n\n"))

        \(reference)

        # letCAD's public names
        \(names.joined(separator: "\n"))
        """
    }

    // the request with the model as it is now. named: code2cad.json's `model`
    public static func request(_ asked: String, files: [String: String], named: String?) -> String {
        let code = files.sorted { $0.key < $1.key }.map { "```swift \($0.key)\n\($0.value.trimmingCharacters(in: .newlines))\n```" }.joined(separator: "\n\n")
        // nobody made the box of a new project, so what is asked for takes its place
        let starter = files.count == 1 && files.allSatisfy { $1 == NewProject.starter(($0 as NSString).deletingPathExtension) }
        let box = starter ? "This is only the box every new project starts with. Unless what I want is about that box, put the new part in its place: the same file and struct name, nothing of the box left.\n\n" : ""
        return "The model now\(named.map { ", which Studio opens as `\($0)`, so keep that name" } ?? ""):\n\n\(code.isEmpty ? "(no files yet)" : code)\n\n\(box)What I want:\n\(asked)"
    }

    public static func correction(_ problems: [String]) -> String {
        "That doesn't work yet:\n" + problems.map { "- \($0)" }.joined(separator: "\n") + "\n\nPut it right. Send every file you change again, whole, as before."
    }

    private static func example(_ folder: URL) -> String? {
        let target = folder.appendingPathComponent("Sources"), files = FileManager.default
        let names = ((try? files.subpathsOfDirectory(atPath: target.path)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
        let blocks = names.compactMap { name in
            (try? String(contentsOf: target.appendingPathComponent(name), encoding: .utf8)).map { "```swift \((name as NSString).lastPathComponent)\n\($0.trimmingCharacters(in: .newlines))\n```" }
        }
        return blocks.isEmpty ? nil : "## \(folder.lastPathComponent)\n\n" + blocks.joined(separator: "\n\n")
    }

    // `public func fillet(_ radius: Double, edges: Edges = .all) -> Modified`, each under the type it belongs to
    static func signatures(in folder: URL) -> [String] {
        let skipped: Set<String> = ["Picking.swift", "Solver.swift", "Exports.swift", "Clearance.swift"]  // for Studio, not for models
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".swift") && !skipped.contains($0) }.sorted()
        return names.flatMap { name in signatures((try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? "") }
    }

    static func signatures(_ text: String) -> [String] {
        var out: [String] = [], owner: String?
        for line in text.components(separatedBy: "\n") {
            let isOwner = line.hasPrefix("extension ") || line.hasPrefix("public extension ")
            guard isOwner || line.contains(#/^\s*(?:@\w+(?:\([^)]*\))? )*public /#), !line.contains("@_disfavoredOverload"), !line.contains(" static func build"), !line.contains("typealias Body") else { continue }
            var kept = line.replacing(#/@\w+(?:\([^)]*\))? /#, with: "").replacing("public ", with: "")
            for end in [" {", " = Edges", " = on("] { if let at = kept.range(of: end) { kept = String(kept[..<at.lowerBound]) } }
            kept = kept.replacing(#/,? *(?:file: String = \#file\w*|line: Int = \#line)/#, with: "")
            if isOwner { owner = kept; continue }  // written once something of it follows
            if let mine = owner, line.first == " " { out.append(mine); owner = nil } else if line.first != " " { owner = nil }
            out.append(kept)
        }
        return out
    }
}
