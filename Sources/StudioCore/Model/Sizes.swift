import Foundation

// Every mark is a comment above a `var` or `let`, long as `// code2cad: requirement Cube: Side` or short as
// `// requirement: Side`. The short one is read only on the line directly above, and only when that line and the rest of
// the comment are what the mark needs; anything else is an ordinary comment. Without a label, `// requirement` or
// `// 5...100`, the name of the `var` or `let` is the label. See shortTag.
// A short one can also end the line of its own `var` or `let`, `var side = 40.0  // 5...100`, unless a mark is above it

// a size marked in the code:
//     // 0.8...6 Wall
//     var wall = 2.0
// or a `true` or `false`, a switch that needs no comment: `var round = true`. `// toggle: Rounded corners` names it, and
// still makes a switch of a number that is 0 or 1,
// or `// 3, 4, 5, 6, 8 Diameter` for one of a few values. The struct name is the group, unless `Group: ` is in
// front of the label. `// advanced: 0.1...0.5 Slip` folds it away with the tuning sizes.
// A `var` that holds an enum is a choice by name, without a comment too, see EnumSize; `// choice: Fin tabs` names it.
// `// size: 0.8...6 Wall` says the same. The long forms are `// code2cad: 0.8...6 Box: Wall`, `// code2cad: toggle …` and `// code2cad: advanced 0.1...0.5 …`
public struct SizeMark: Sendable, Equatable {
    public var key, owner, field, file, group, label: String
    public var min, max, value: Double
    public var toggle: Bool
    public var isBool = false  // a toggle written `true` or `false`, 1 or 0 in `value`; the others are the numbers 0 and 1
    public var choices: [Double]? = nil  // the only values allowed, from small to large, nil for a range or a toggle
    public var names: [String]? = nil  // an enum's cases, whose places from 0 are the choices
    public var titles: [String]? = nil  // and how they're shown
    public var type: String? = nil  // the enum, as the code calls it there
    public var line: Int  // of the var, from 0
    public var column = 0  // of the case written, for an enum
    public var advanced = false  // tuning, folded away in the viewer until asked for
    public var isWhole = false  // an `Int`, a count of something: its slider moves in whole steps
    public var isPlain = false  // a switch without a comment: when it can't be changed, nothing is said about it
}

// a colour marked in the code, read from the text only, so changing it needs no build:
//     // color: lid, lid_*
//     var color = "#e8994a"
// it colours the parts named, `*` matches anything; without names, the layer whose code is in its struct.
// letCAD's own colours are marks too, without the comment: a struct's `let color = "#e8994a"`, and `.color("#e8994a")`,
// with `call` set. A build says which parts they paint, see PartPaint
public struct ColorMark: Sendable, Equatable, Codable {
    public var key, owner, field, file: String
    public var value: String  // "#e8994a"
    public var parts: [String]
    public var line, column: Int  // of the "#", from 0, in UTF-16 like the page counts
    public var call: Bool?  // true for a `.color("#…")`, whose key is "File.swift:line:column" of its "(", from 1

    public init(key: String, owner: String, field: String, file: String, value: String, parts: [String], line: Int, column: Int, call: Bool? = nil) {
        (self.key, self.owner, self.field, self.file, self.value, self.parts, self.line, self.column, self.call) = (key, owner, field, file, value, parts, line, column, call)
    }

    // the `color` this struct's solids have
    func isProperty(of owner: String) -> Bool { call != true && field == "color" && self.owner == owner }
}

// a requirement marked in the code: what the design must meet, not a size to try. Read from the text only, never a slider:
//     // requirement: wall(cup, cap) Print: Minimum wall
//     let minimumWall = 1.2
// `wall(parts)` checks that the parts are nowhere thinner, `gap(a / b, c)` that the pairs, or every pair a part is in,
// are at least that far apart. Without either it drives the geometry, like a strap width, and is only shown
public struct RequirementMark: Sendable, Equatable, Codable {
    public enum Check: String, Sendable, Codable { case wall, gap }
    public var key, owner, field, file, group, label: String
    public var value: Double  // mm
    public var check: Check?  // nil when it only drives the geometry
    public var parts: [String]  // part names for wall, empty for every printed part; pairs "a / b" or names for gap. * matches anything
    public var line: Int  // of the let or var, from 0
}

// a number kept in a `let`, without a comment: `let side = 34.0` in a type, or beside the types. Listed in the viewer for
// what it is, never a slider. A `let` with a requirement above it is only a requirement, and those inside a function or a
// `body`, formulas, texts and colours are left out: the text alone doesn't say what they come to, or they aren't numbers
public struct ConstantMark: Sendable, Equatable, Codable {
    public var key, field, file, group, label: String  // the group is the type it is in, empty beside the types
    public var value: Double  // as written, in mm, degrees or a count: the code doesn't say
    public var line: Int  // of the let, from 0

    // numbers close to it, to see what it changes: enough to move a surface, then a whole one where the code counts
    public func nudged() -> [String] {
        let step = abs(value) < 4 ? max(0.1, 0.15 * abs(value)) : min(1, max(0.4, 0.04 * abs(value)))
        let near = [value + step, value - step].filter { $0 > 0 || value <= 0 }.map { fixed($0, 4) }
        guard value == value.rounded(), abs(value) < 1e6 else { return near }
        return near + [value + 1, value - 1].filter { $0 > 0 || value <= 0 }.map { String(Int($0)) }
    }

    // where its number is in its file, nil when it isn't on its line any more
    public func place(in text: String) -> (column: Int, old: String)? {
        guard let (line, at) = found(in: text.components(separatedBy: "\n")) else { return nil }
        return (line[..<at.lowerBound].utf16.count, String(line[at]))
    }

    // its file with another number for it
    public func setting(_ number: String, in text: String) -> String? {
        var lines = text.components(separatedBy: "\n")
        guard let at = found(in: lines)?.at else { return nil }
        lines[line].replaceSubrange(at, with: number)
        return lines.joined(separator: "\n")
    }

    private func found(in lines: [String]) -> (line: String, at: Range<String.Index>)? {
        guard lines.indices.contains(line), let regex = try? Regex("\\b\(field)\\s*(?::\\s*[\\w.]+\\s*)?=\\s*(-?[0-9][0-9_]*(?:\\.[0-9_]+)?)"),
              let at = lines[line].firstMatch(of: regex)?.output[1].range else { return nil }
        return (lines[line], at)
    }
}

public struct SizeScan: Sendable {
    public var marks: [SizeMark] = []
    public var colors: [ColorMark] = []
    public var requirements: [RequirementMark] = []
    public var constants: [ConstantMark] = []
    // the constants, and the requirements that drive the shape as `need:key`: the numbers whose surfaces can be found by changing them
    public var lets: [ConstantMark] {
        constants + requirements.filter { $0.check == nil }.map {
            ConstantMark(key: "need:\($0.key)", field: $0.field, file: $0.file, group: $0.group, label: $0.label, value: $0.value, line: $0.line)
        }
    }
    public var problems: [String] = []
    public var children: [String: [(name: String, type: String)]] = [:]  // `var name = Type()` in each struct

    // property names from the root type to the struct, nil when it can't be reached
    public func path(to owner: String, from root: String) -> [String]? {
        var queue: [(String, [String])] = [(root, [])]
        var seen: Set<String> = [root]
        while !queue.isEmpty {
            let (type, path) = queue.removeFirst()
            if type == owner { return path }
            for child in children[type] ?? [] where !seen.contains(child.type) {
                seen.insert(child.type)
                queue.append((child.type, path + [child.name]))
            }
        }
        return nil
    }
}

nonisolated(unsafe) private let typeLine = /^\s*(?:(?:public|private|fileprivate|internal|final|indirect|nonisolated|@\w+)\s+)*(?:struct|extension|enum|actor|class(?!\s+(?:func|var|let|subscript)\b))\s+(\w+)/
nonisolated(unsafe) private let childLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?var\s+(\w+)\s*=\s*(\w+)\(\)/
nonisolated(unsafe) private let markLine = /^\s*\/\/\s*code2cad:\s*(.*?)\s*$/
nonisolated(unsafe) private let shortLine = /^\s*\/\/\s*(?:(size:?|toggle:|advanced:?|requirement:|colou?r:)\s+(.*?)|(colou?r|requirement|toggle|advanced):?)\s*$/
// a slider without a keyword: a range, or a list that isn't prose like "3, 4 or 5 mm"
nonisolated(unsafe) private let bareLine = /^\s*\/\/\s*(-?[0-9.]+\s*\.\.\.\s*-?[0-9].*?|-?[0-9.]+(?:\s*,\s*-?[0-9.]+)+(?!\s*(?:,|or\b|and\b|to\b)).*?)\s*$/
// what comes before the label, alone
nonisolated(unsafe) private let unlabelled = /^(?:|toggle|(?:wall|gap)\s*\([^)]*\)|-?[0-9.]+\s*\.\.\.\s*-?[0-9.]+|-?[0-9.]+(?:\s*,\s*-?[0-9.]+)+)$/
nonisolated(unsafe) private let partList = /^[^\s,]+(?:\s*,\s*[^\s,]+)*$/
nonisolated(unsafe) private let typedSizeLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?var\s+(\w+):\s*Double\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)/
// a count, `var rows: Int = 2`. One with decimals doesn't compile, and Swift says so better than a slider would
nonisolated(unsafe) private let countLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?var\s+(\w+):\s*Int\s*=\s*(-?[0-9]+)(?![0-9_.])/
nonisolated(unsafe) private let untypedSizeLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?var\s+(\w+)\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)\s*(?:\/\/.*)?$/
nonisolated(unsafe) private let boolLine = /^\s*(?:(public|private|fileprivate|internal)\s+)?var\s+(\w+)(?:\s*:\s*Bool)?\s*=\s*(true|false)\s*(?:\/\/.*)?$/
// what the comment of an enum's `var` can say, which needs none
nonisolated(unsafe) private let choiceComment = /^\s*\/\/\s*(choice|advanced)(:)?(?:\s+(?:([^:]+?):\s+)?(.+?))?\s*$/
nonisolated(unsafe) let letCADImport = /(?m)^\s*(?:@\w+\s+)*import\s+(?:LetCAD|Parts)\b/

// a `var` that holds a Double, an Int or a Bool, with its name and value. Without a type, a whole number is a Double only where
// LetCAD is imported: elsewhere Swift makes `var side = 34` an Int nobody asked for, so it gets no slider
private func sizeLine(_ line: String, wholeIsDouble: Bool) -> (name: String, value: Double, isBool: Bool, isWhole: Bool)? {
    if let found = line.firstMatch(of: boolLine) { return (String(found.2), sizeNumber(String(found.3)), true, false) }
    if let found = line.firstMatch(of: typedSizeLine) { return (String(found.1), Double(found.2)!, false, false) }
    if let found = line.firstMatch(of: countLine) { return (String(found.1), Double(found.2)!, false, true) }
    guard let found = line.firstMatch(of: untypedSizeLine), wholeIsDouble || found.2.contains(".") else { return nil }
    return (String(found.1), Double(found.2)!, false, false)
}

// a member that is a switch without a comment, since only on and off make sense for it. A private one is the code's own business
private func plainSwitch(_ line: String) -> (name: String, value: Double)? {
    guard let found = line.firstMatch(of: boolLine), found.1?.hasSuffix("private") != true else { return nil }
    return (String(found.2), sizeNumber(String(found.3)))
}
nonisolated(unsafe) private let colorSpec = /^colou?r(?:\s+(.+))?$/
nonisolated(unsafe) private let colorLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?(?:var|let)\s+(\w+)(?:\s*:\s*(?:String|Color))?\s*=\s*"(#[0-9A-Fa-f]{6})"/
nonisolated(unsafe) private let colorCall = /\.color\(\s*"(#[0-9A-Fa-f]{6})"\s*\)/
// the `color` of a solid, `let color = "#e8994a"`, `var color: Color = "#e8994a"` or `var color: Color { "#e8994a" }`
nonisolated(unsafe) private let colorProperty = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?(?:var|let)\s+(color)(?:\s*:\s*(?:Color|String))?\s*(?:=|\{)\s*(?:Color\(\s*)?"(#[0-9A-Fa-f]{6})"\s*\)?\s*\}?\s*(?:\/\/.*)?$/
nonisolated(unsafe) private let requirementSpec = /^requirement(?:\s+(wall|gap)(?:\s*\(([^)]*)\)|(?=\s)))?(?:\s+(?:([^:]+?):\s+)?(.+))?$/
// in the short form `wall` and `gap` need their parentheses, so `// requirement: wall thickness` is only a label
nonisolated(unsafe) private let shortRequirementSpec = /^requirement(?:\s+(wall|gap)\s*\(([^)]*)\))?(?:\s+(?:([^:]+?):\s+)?(.+))?$/
nonisolated(unsafe) private let requirementLine = /^\s*(?:(?:public|private|fileprivate|internal|static|nonisolated)\s+)*(?:let|var)\s+(\w+)(?:\s*:\s*(?:Double|Int|Float|CGFloat))?\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)\s*(?:\/\/.*)?$/
nonisolated(unsafe) private let letLine = /^\s*(?:(?:public|package|private|fileprivate|internal|static|final|nonisolated(?:\(unsafe\))?|@\w+)\s+)*let\s+(.+)$/
nonisolated(unsafe) private let constant = /^\s*(\w+)\s*(?::\s*(?:Double|Float|CGFloat|U?Int[0-9]*)\s*)?=\s*([-+]?[0-9][0-9_]*(?:\.[0-9][0-9_]*)?(?:[eE][-+]?[0-9]+)?)\s*$/
nonisolated(unsafe) private let specText = /^(?:toggle|(-?[0-9.]+)\s*\.\.\.\s*(-?[0-9.]+)|(-?[0-9.]+(?:\s*,\s*-?[0-9.]+)+))\s+(?:([^:]+?):\s+)?(.+)$/

// what a short comment says in the words of the long one, `requirement Side` for `// requirement: Side`, or nil when it is
// an ordinary comment: a problem in the marks stops the build, so prose that happens to start like one must not be one
private func shortTag(_ line: String, above next: String?, wholeIsDouble: Bool) -> String? {
    guard let next else { return nil }
    let size = sizeLine(next, wholeIsDouble: wholeIsDouble)
    var kind = "size", rest = "", colon = false
    if let found = line.firstMatch(of: shortLine), let word = found.1 ?? found.3 {
        kind = word.filter { $0 != ":" }
        rest = found.2.map(String.init) ?? ""
        colon = word.hasSuffix(":")
    } else if let found = line.firstMatch(of: bareLine) {
        rest = String(found.1)
    } else {
        return nil
    }
    if kind.hasPrefix("colo") {
        return next.contains(colorLine) && (rest.isEmpty || rest.contains(partList)) ? "color \(rest)".trimmingCharacters(in: .whitespaces) : nil
    }
    if rest.contains(unlabelled), let name = next.firstMatch(of: requirementLine).map({ String($0.1) }) ?? size?.name {
        rest += (rest.isEmpty ? "" : " ") + words(name)
    }
    switch kind {
    case "requirement":
        return next.contains(requirementLine) ? "requirement \(rest)" : nil
    default:
        var spec = kind == "toggle" ? "toggle \(rest)" : rest
        // a `true` can only be a switch, so `// advanced` and `// advanced: Label` say enough
        if size?.isBool == true, kind == "advanced", !rest.hasPrefix("toggle "), colon || rest == size.map({ words($0.name) }) { spec = "toggle \(rest)" }
        guard let size, spec.contains(specText), !size.isBool || spec.hasPrefix("toggle ") else { return nil }
        return kind == "advanced" ? "advanced \(spec)" : spec
    }
}

// the comment that ends a line of code, from its `//`, not one inside a string
private func trailingComment(_ line: String) -> String? {
    var rest = Substring(line), quoted = false
    while let c = rest.first {
        if !quoted, rest.hasPrefix("//") { return String(rest) }
        if quoted, c == "\\" {
            rest = rest.dropFirst(2)
            continue
        }
        if c == "\"" { quoted.toggle() }
        rest = rest.dropFirst()
    }
    return nil
}

// a name in code as a label: "Wall thickness" for wallThickness, "Inner ID" for innerID
public func words(_ name: String) -> String {
    let parts = name.replacing(/([a-z0-9])([A-Z])/) { "\($0.1) \($0.2)" }.replacing(/([A-Z])([A-Z][a-z])/) { "\($0.1) \($0.2)" }
        .split(whereSeparator: { $0 == " " || $0 == "_" })
        .map { $0.count > 1 && $0 == $0.uppercased() ? String($0) : $0.lowercased() }
    let text = parts.joined(separator: " ")
    return text.isEmpty ? name : text.prefix(1).uppercased() + text.dropFirst()
}

// which type each line is in, by counting braces outside strings and comments
private struct Nesting {
    private var open: [String?] = []  // for each open brace, the type it is the body of
    private var waiting: String?  // a type whose brace hasn't come yet
    private var comments = 0, inText = false  // a block comment, a \"\"\" string

    // directly in a type or in the file, not in a function, a `body` or a comment
    var isAtMembers: Bool { comments == 0 && !inText && waiting == nil && (open.last ?? "") != nil }

    var owner: String { waiting ?? open.last { $0 != nil }.flatMap { $0 } ?? "" }

    mutating func declares(_ line: String) {
        if comments == 0, !inText, let found = line.firstMatch(of: typeLine) { waiting = String(found.1) }
    }

    mutating func read(_ line: String) {
        var rest = Substring(line), quoted = false
        while let c = rest.first {
            if inText {
                if rest.hasPrefix("\"\"\"") { inText = false; rest = rest.dropFirst(3) } else { rest = rest.dropFirst(c == "\\" ? 2 : 1) }
            } else if comments > 0 {
                if rest.hasPrefix("*/") { comments -= 1; rest = rest.dropFirst(2) } else if rest.hasPrefix("/*") { comments += 1; rest = rest.dropFirst(2) } else { rest = rest.dropFirst() }
            } else if quoted {
                if c == "\"" { quoted = false }
                rest = rest.dropFirst(c == "\\" ? 2 : 1)
            } else if rest.hasPrefix("//") {
                return
            } else if rest.hasPrefix("/*") {
                comments = 1
                rest = rest.dropFirst(2)
            } else if rest.hasPrefix("\"\"\"") {
                inText = true
                rest = rest.dropFirst(3)
            } else {
                if c == "\"" { quoted = true }
                if c == "{" { open.append(waiting); waiting = nil }
                if c == "}" { _ = open.popLast() }
                rest = rest.dropFirst()
            }
        }
    }
}

// the numbers a line keeps in a `let`, several for `let wall = 4.0, foot = 6.0`
private func constants(in line: String) -> [(name: String, value: Double)] {
    guard let found = line.firstMatch(of: letLine) else { return [] }
    var pieces = [""], depth = 0, quoted = false
    var rest = found.1
    while let c = rest.first, quoted || !(rest.hasPrefix("//") || rest.hasPrefix("/*") || c == ";") {
        if quoted, c == "\\" {
            rest = rest.dropFirst(2)
            continue
        }
        if c == "\"" { quoted.toggle() }
        if !quoted, "([{".contains(c) { depth += 1 }
        if !quoted, ")]}".contains(c) { depth -= 1 }
        if c == ",", depth == 0, !quoted { pieces.append("") } else { pieces[pieces.count - 1].append(c) }
        rest = rest.dropFirst()
    }
    return pieces.compactMap { piece in
        guard let one = piece.firstMatch(of: constant), let value = Double(one.2.filter { $0 != "_" }) else { return nil }
        return (String(one.1), value)
    }
}

// an enum's `var`, with the comment at the end of its line, or the one above it, which counts more
private func choiceMark(_ size: EnumSize, file: String, line: String, above: String?) -> SizeMark {
    let owner = size.owner.last!
    var mark = SizeMark(key: size.field, owner: owner, field: size.field, file: file, group: owner, label: words(size.field),
                        min: 0, max: Double(size.names.count - 1), value: Double(size.value), toggle: false, choices: size.names.indices.map(Double.init),
                        names: size.names, titles: size.titles, type: size.type, line: size.line, column: size.column, isPlain: true)
    for comment in [above, trailingComment(line)] {
        // `// advanced settings are below` is prose
        guard let said = comment?.firstMatch(of: choiceComment), said.2 != nil || said.1 == "advanced" && said.4 == nil else { continue }
        mark.advanced = said.1 == "advanced"
        if let label = said.4 { mark.label = String(label) }
        if let group = said.3 { mark.group = String(group) }
        break
    }
    return mark
}

public func scanSizes(_ files: [String: String]) -> SizeScan {
    var scan = SizeScan()
    let enums = EnumSize.find(in: files)
    for (file, text) in files.sorted(by: { $0.key < $1.key }) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let wholeIsDouble = text.contains(letCADImport)
        var nesting = Nesting()
        var pending: (spec: String, line: Int, short: Bool)?
        for (i, line) in lines.enumerated() {
            nesting.declares(line)
            let owner = nesting.owner
            defer { nesting.read(line) }
            if let found = line.firstMatch(of: childLine) { scan.children[owner, default: []].append((String(found.1), String(found.2))) }
            scan.colors += colorCalls(in: line, at: i, file: file, owner: owner)
            if let found = line.firstMatch(of: markLine) {
                pending = (String(found.1), i, false)
                continue
            }
            if pending == nil, let spec = shortTag(line, above: i + 1 < lines.count ? lines[i + 1] : nil, wholeIsDouble: wholeIsDouble) {
                pending = (spec, i, true)
                continue
            }
            // only a member's: a variable in a function can't be a slider, so its comment must not stop the build
            if pending == nil, nesting.isAtMembers, let comment = trailingComment(line), let spec = shortTag(comment, above: line, wholeIsDouble: wholeIsDouble) {
                pending = (spec, i, true)
            }
            if !(pending?.spec.contains(colorSpec) ?? false), !scan.colors.contains(where: { $0.isProperty(of: owner) }),
               let found = line.firstMatch(of: colorProperty) {
                let column = line.utf16.distance(from: line.startIndex, to: found.2.startIndex)
                scan.colors.append(ColorMark(key: "\(owner).color", owner: owner, field: "color", file: file, value: String(found.2), parts: [], line: i, column: column))
            }
            if !(pending?.spec.hasPrefix("requirement") ?? false), nesting.isAtMembers {
                scan.constants += constants(in: line).map {
                    ConstantMark(key: "\(file):\(i + 1):\($0.name)", field: $0.name, file: file, group: owner, label: words($0.name), value: $0.value, line: i)
                }
            }
            if pending == nil, nesting.isAtMembers, !owner.isEmpty, let found = plainSwitch(line) {
                scan.marks.append(SizeMark(key: found.name, owner: owner, field: found.name, file: file, group: owner, label: words(found.name),
                                           min: 0, max: 1, value: found.value, toggle: true, isBool: true, line: i, isPlain: true))
                continue
            }
            if pending == nil, let size = enums[file]?.first(where: { $0.line == i }) {
                scan.marks.append(choiceMark(size, file: file, line: line, above: i > 0 ? lines[i - 1] : nil))
                continue
            }
            guard let mark = pending, !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            pending = nil
            let at = "\(file), line \(mark.line + 1)"
            if let spec = mark.spec.firstMatch(of: colorSpec) {
                guard let color = line.firstMatch(of: colorLine) else {
                    scan.problems.append("\(at): put `var color = \"#e8994a\"` right after the code2cad: color comment")
                    continue
                }
                let parts = spec.1.map { $0.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init) } ?? []
                let column = line.utf16.distance(from: line.startIndex, to: color.2.startIndex)
                scan.colors.append(ColorMark(key: "\(owner).\(color.1)", owner: owner, field: String(color.1), file: file,
                                             value: String(color.2), parts: parts, line: i, column: column))
                continue
            }
            if mark.spec == "requirement" || mark.spec.hasPrefix("requirement ") {
                guard let spec = mark.spec.firstMatch(of: mark.short ? shortRequirementSpec : requirementSpec), let label = spec.4 else {
                    scan.problems.append("\(at): write `// requirement: Label`, `// requirement: wall(part, part) Label` or `// requirement: gap(part / part) Label`")
                    continue
                }
                guard let value = line.firstMatch(of: requirementLine) else {
                    scan.problems.append("\(at): put `let name = 1.2` right after the code2cad: requirement comment, with a number, not a formula")
                    continue
                }
                let check = spec.1.flatMap { RequirementMark.Check(rawValue: String($0)) }
                let parts = (spec.2.map(String.init) ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                if check == .gap && parts.isEmpty {
                    scan.problems.append("\(at): say which parts the gap is between, like `gap(battery / cup)`")
                    continue
                }
                let field = String(value.1)
                scan.requirements.append(RequirementMark(key: field, owner: owner, field: field, file: file, group: spec.3.map(String.init) ?? (owner.isEmpty ? "Requirements" : owner),
                                                         label: String(label), value: Double(value.2)!, check: check, parts: parts, line: i))
                continue
            }
            var spec = mark.spec
            let advanced = spec.hasPrefix("advanced ")
            if advanced { spec = String(spec.dropFirst("advanced ".count)).trimmingCharacters(in: .whitespaces) }
            guard let size = sizeLine(line, wholeIsDouble: wholeIsDouble) else {
                scan.problems.append("\(at): put `var name: Double = value` or `var name = true` right after the code2cad: comment")
                continue
            }
            guard let spec = spec.firstMatch(of: specText) else {
                scan.problems.append("\(at): write `// 0.5...4 Label`, `// 3, 4, 6 Label`, `// toggle: Label`, `// color: part` or `// requirement: Label`, or `// advanced: 0.5...4 Label` to fold a size away")
                continue
            }
            var choices: [Double]?
            if let list = spec.3 {
                let numbers = list.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) ?? .nan }
                guard !numbers.contains(where: \.isNaN) else {
                    scan.problems.append("\(at): the choices must be numbers, like `3, 4, 6`")
                    continue
                }
                choices = Array(Set(numbers)).sorted()
            }
            let toggle = spec.1 == nil && choices == nil
            let (low, high): (Double, Double) = choices.map { ($0.first!, $0.last!) } ?? (toggle ? (0.0, 1.0) : (Double(spec.1!) ?? .nan, Double(spec.2!) ?? .nan))
            guard toggle || !size.isBool else {
                scan.problems.append("\(at): \(size.name) is true or false, write `// toggle: Label`")
                continue
            }
            guard low < high else {
                scan.problems.append(choices == nil ? "\(at): the range must go from small to large" : "\(at): give at least two different choices")
                continue
            }
            guard !size.isWhole || (choices ?? [low, high]).allSatisfy({ $0 == $0.rounded() }) else {
                scan.problems.append("\(at): \(size.name) is an Int, so its \(choices == nil ? "range" : "choices") must be whole numbers too")
                continue
            }
            let field = size.name
            scan.marks.append(SizeMark(key: field, owner: owner, field: field, file: file, group: spec.4.map(String.init) ?? owner,
                                       label: String(spec.5), min: low, max: high, value: size.value, toggle: toggle, isBool: size.isBool, choices: choices, line: i, advanced: advanced, isWhole: size.isWhole))
        }
        if let mark = pending { scan.problems.append("\(file), line \(mark.line + 1): nothing after the code2cad: comment") }
    }
    // the same name in two structs gets the struct name in front
    let names = Dictionary(grouping: scan.marks, by: \.field)
    for i in scan.marks.indices where names[scan.marks[i].field]!.count > 1 { scan.marks[i].key = "\(scan.marks[i].owner).\(scan.marks[i].field)" }
    let required = Dictionary(grouping: scan.requirements, by: \.field)
    for i in scan.requirements.indices where required[scan.requirements[i].field]!.count > 1 {
        scan.requirements[i].key = "\(scan.requirements[i].owner).\(scan.requirements[i].field)"
    }
    return scan
}

// `.color("#5b8ec4")` calls on a line, not commented out. The key is where Swift's `#line` and `#column` put the call
private func colorCalls(in line: String, at i: Int, file: String, owner: String) -> [ColorMark] {
    guard line.contains(".color(") else { return [] }
    let comment = line.firstRange(of: "//")?.lowerBound
    return line.matches(of: colorCall).compactMap { found in
        if let comment, comment < found.range.lowerBound { return nil }
        let paren = line.utf8.distance(from: line.startIndex, to: line.index(found.range.lowerBound, offsetBy: ".color".count)) + 1
        return ColorMark(key: "\(file):\(i + 1):\(paren)", owner: owner, field: "color", file: file, value: String(found.1), parts: [],
                         line: i, column: line.utf16.distance(from: line.startIndex, to: found.1.startIndex), call: true)
    }
}

// sizes in the group order of the config, then in the order found
public func ordered(_ marks: [SizeMark], groups: [String]?) -> [SizeMark] {
    let order = (groups ?? []) + marks.map(\.group)
    return marks.enumerated().sorted {
        let (a, b) = (order.firstIndex(of: $0.element.group)!, order.firstIndex(of: $1.element.group)!)
        return a != b ? a < b : $0.offset < $1.offset
    }.map(\.element)
}
