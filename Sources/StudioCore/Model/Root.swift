import Foundation

// What the viewer opens in a model's code. Either a type with a `build(draft:)`, `Model` unless code2cad.json names another,
// or, without one, only solids written with letCAD: the one `struct CubeInBox: Assembly`, or the one `struct Cube: Solid`
public enum ModelRoot: Sendable, Equatable {
    case model(String)
    case solid(String)

    public var name: String {
        switch self { case .model(let name), .solid(let name): name }
    }

    // nil when there is no model in the code. texts: the target's files by name; named: code2cad.json's `model`
    public static func find(in texts: [String: String], named: String? = nil) throws -> ModelRoot? {
        let code = texts.sorted { $0.key < $1.key }.map { withoutCommentsAndStrings($0.value) }
        let wanted = named ?? "Model"
        let declares = try Regex("\\bstruct\\s+\(NSRegularExpression.escapedPattern(for: wanted))\\b")
        let solids = code.filter { $0.contains(/(?m)^\s*(?:@\w+\s+)*import\s+(?:LetCAD|Parts)\b/) }.flatMap(declared)
        if code.contains(where: { $0.contains(declares) }) {
            // it may be a solid itself; one that has a `build` is asked for that, as before
            let builds = code.contains { $0.contains(/\bfunc\s+build\s*\(\s*draft\b/) }
            return !builds && solids.contains { $0.name == wanted } ? .solid(wanted) : .model(wanted)
        }
        if let named { throw ConfigError("code2cad.json asks for the model \(named), and there is no `struct \(named)`") }
        let assemblies = solids.filter { $0.kind == "Assembly" }.map(\.name)
        if assemblies.count > 1 { throw ConfigError("Several assemblies: \(assemblies.joined(separator: ", ")). Say which to show in code2cad.json, like \"model\": \"\(assemblies[0])\"") }
        if let only = assemblies.first ?? (solids.count == 1 ? solids[0].name : nil) { return .solid(only) }
        guard solids.count > 1 else { return nil }
        throw ConfigError("Several parts: \(solids.map(\.name).joined(separator: ", ")). Say how they go together in an Assembly.swift, `struct Together: Assembly { var body: some Solid { … } }`")
    }

    // `struct Cube: Solid` and `struct CubeInBox: Assembly`, in that code or in an extension; private ones are only used by others
    private static func declared(_ code: String) -> [(name: String, kind: String)] {
        code.matches(of: /(?m)^[ \t]*(?:(?:public|internal|package)\s+)?struct\s+(\w+)\s*:([^{]*)\{/).compactMap { found in
            let kinds = found.2.split { !($0.isLetter || $0.isNumber || $0 == "_") }.map(String.init)
            return kinds.contains("Assembly") ? (String(found.1), "Assembly") : kinds.contains("Solid") ? (String(found.1), "Solid") : nil
        }
    }

    // the file each struct is in, for the viewer to show its code
    public static func files(of texts: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for (file, text) in texts.sorted(by: { $0.key < $1.key }) {
            for found in withoutCommentsAndStrings(text).matches(of: /\bstruct\s+(\w+)/) { out[String(found.1)] = out[String(found.1)] ?? file }
        }
        return out
    }
}

// A model of solids only makes them where it likes, `Container(inside: cube.side)`, so its sizes can't be reached from
// one value. They're set where the code writes them instead: the model is compiled from a copy that asks for each size
// with a slider, as the live program asks for each number. Lines stay where they are
struct SizeAsking {
    var texts: [String: String]
    private var defaults: [String] = []

    // marks: the sizes, whose place in the list is their number. texts: the code, or the code with its numbers asked for
    init(_ marks: [SizeMark], in texts: [String: String]) {
        self.texts = texts
        for (i, mark) in marks.enumerated() {
            defaults.append("\(mark.value)")
            let value = mark.isBool ? /=\s*(code2cadFlag\([^)]*\)|true|false)/ : /=\s*(code2cad(?:Whole|Decimal)\([^)]*\)|-?[0-9]+(?:\.[0-9]+)?)/
            let named = /=\s*(code2cadCase\([^)]*\)|[\w.]*\.\w+)/
            guard var lines = self.texts[mark.file]?.components(separatedBy: "\n"), lines.indices.contains(mark.line),
                  let found = lines[mark.line].firstMatch(of: mark.names == nil ? value : named) else { continue }
            let written = String(found.1)
            if let names = mark.names {
                // by name, as the file with the answers can't always see the enum. The live program may have been told another
                let told = written.firstMatch(of: /^code2cadCase\((\d+)/), name = "\"\(names[Int(mark.value)])\""
                let list = names.map { "\"\($0)\"" }.joined(separator: ", ")
                defaults[i] = "Double([\(list)].firstIndex(of: \(told.map { "code2cadNumbers[\($0.1)] ?? " } ?? "")\(name)) ?? \(Int(mark.value)))"
                lines[mark.line].replaceSubrange(found.1.startIndex..<found.1.endIndex, with: "code2cadChoice(\(i), [\(names.map { "\(mark.type ?? "").\($0)" }.joined(separator: ", "))], \(written))")
                self.texts[mark.file] = lines.joined(separator: "\n")
                continue
            }
            defaults[i] = mark.isBool ? "\(written) ? 1 : 0" : written
            lines[mark.line].replaceSubrange(found.1.startIndex..<found.1.endIndex, with: "\(mark.isBool ? "code2cadSwitch" : mark.isWhole ? "code2cadCount" : "code2cadSize")(\(i), \(written))")
            self.texts[mark.file] = lines.joined(separator: "\n")
        }
    }

    // compiled with them
    var answers: String {
        """
        // generated by code2CAD, changes are overwritten
        nonisolated(unsafe) var code2cadSizes: [Double] = []

        func code2cadSize(_ place: Int, _ written: @autoclosure () -> Double) -> Double {
            code2cadSizes.indices.contains(place) ? code2cadSizes[place] : written()
        }

        func code2cadCount(_ place: Int, _ written: @autoclosure () -> Int) -> Int {
            code2cadSizes.indices.contains(place) ? Int(code2cadSizes[place].rounded()) : written()
        }

        func code2cadSwitch(_ place: Int, _ written: @autoclosure () -> Bool) -> Bool {
            code2cadSizes.indices.contains(place) ? code2cadSizes[place] != 0 : written()
        }

        func code2cadChoice<T>(_ place: Int, _ cases: @autoclosure () -> [T], _ written: @autoclosure () -> T) -> T {
            code2cadSizes.indices.contains(place) ? cases()[Int(code2cadSizes[place])] : written()
        }

        // each size as the code writes it, a switch as 1 or 0, an enum's case as its place
        func code2cadWritten(_ place: Int) -> Double {
            switch place {
        \(defaults.enumerated().map { "    case \($0.offset): return \($0.element)" }.joined(separator: "\n"))
            default: return 0
            }
        }

        """
    }
}
