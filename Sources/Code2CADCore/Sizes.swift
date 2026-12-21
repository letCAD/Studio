import Foundation

// a size marked in the code:
//     // code2cad: 0.8...6 Box: Wall
//     var wall: Double = 2.0
// or `// code2cad: toggle Lid: Label recess` for 0 or 1,
// or `// code2cad: 3, 4, 5, 6, 8 Screw: Diameter` for one of a few values. Without a group, the struct name is the group
public struct SizeMark: Sendable, Equatable {
    public var key, owner, field, file, group, label: String
    public var min, max, value: Double
    public var toggle: Bool
    public var choices: [Double]? = nil  // the only values allowed, from small to large, nil for a range or a toggle
    public var line: Int  // of the var, from 0
}

// a colour marked in the code, read from the text only, so changing it needs no build:
//     // code2cad: color lid, lid_*
//     var color = "#e8994a"
// it colours the parts named, `*` matches anything; without names, the layer whose code is in its struct
public struct ColorMark: Sendable, Equatable, Codable {
    public var key, owner, field, file: String
    public var value: String  // "#e8994a"
    public var parts: [String]
    public var line, column: Int  // of the "#", from 0, in UTF-16 like the page counts

    public init(key: String, owner: String, field: String, file: String, value: String, parts: [String], line: Int, column: Int) {
        (self.key, self.owner, self.field, self.file, self.value, self.parts, self.line, self.column) = (key, owner, field, file, value, parts, line, column)
    }
}

public struct SizeScan: Sendable {
    public var marks: [SizeMark] = []
    public var colors: [ColorMark] = []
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

nonisolated(unsafe) private let typeLine = /^\s*(?:(?:public|private|fileprivate|internal|final)\s+)*(?:struct|extension)\s+(\w+)/
nonisolated(unsafe) private let childLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?var\s+(\w+)\s*=\s*(\w+)\(\)/
nonisolated(unsafe) private let markLine = /^\s*\/\/\s*code2cad:\s*(.*?)\s*$/
nonisolated(unsafe) private let sizeLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?var\s+(\w+):\s*Double\s*=\s*(-?[0-9]+(?:\.[0-9]+)?)/
nonisolated(unsafe) private let colorSpec = /^colou?r(?:\s+(.+))?$/
nonisolated(unsafe) private let colorLine = /^\s*(?:(?:public|private|fileprivate|internal)\s+)?(?:var|let)\s+(\w+)(?:\s*:\s*String)?\s*=\s*"(#[0-9A-Fa-f]{6})"/
nonisolated(unsafe) private let specText = /^(?:toggle|(-?[0-9.]+)\s*\.\.\.\s*(-?[0-9.]+)|(-?[0-9.]+(?:\s*,\s*-?[0-9.]+)+))\s+(?:([^:]+?):\s+)?(.+)$/

public func scanSizes(_ files: [String: String]) -> SizeScan {
    var scan = SizeScan()
    for (file, text) in files.sorted(by: { $0.key < $1.key }) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var owner = ""
        var pending: (spec: String, line: Int)?
        for (i, line) in lines.enumerated() {
            if let found = line.firstMatch(of: typeLine) { owner = String(found.1) }
            if let found = line.firstMatch(of: childLine) { scan.children[owner, default: []].append((String(found.1), String(found.2))) }
            if let found = line.firstMatch(of: markLine) {
                pending = (String(found.1), i)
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
            guard let size = line.firstMatch(of: sizeLine) else {
                scan.problems.append("\(at): put `var name: Double = value` right after the code2cad: comment")
                continue
            }
            guard let spec = mark.spec.firstMatch(of: specText) else {
                scan.problems.append("\(at): write `// code2cad: 0.5...4 Group: Label`, `// code2cad: 3, 4, 6 Group: Label`, `// code2cad: toggle Group: Label` or `// code2cad: color part`")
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
            guard low < high else {
                scan.problems.append(choices == nil ? "\(at): the range must go from small to large" : "\(at): give at least two different choices")
                continue
            }
            let field = String(size.1)
            scan.marks.append(SizeMark(key: field, owner: owner, field: field, file: file, group: spec.4.map(String.init) ?? owner,
                                       label: String(spec.5), min: low, max: high, value: Double(size.2)!, toggle: toggle, choices: choices, line: i))
        }
        if let mark = pending { scan.problems.append("\(file), line \(mark.line + 1): nothing after the code2cad: comment") }
    }
    // the same name in two structs gets the struct name in front
    let names = Dictionary(grouping: scan.marks, by: \.field)
    for i in scan.marks.indices where names[scan.marks[i].field]!.count > 1 { scan.marks[i].key = "\(scan.marks[i].owner).\(scan.marks[i].field)" }
    return scan
}

// sizes in the group order of the config, then in the order found
public func ordered(_ marks: [SizeMark], groups: [String]?) -> [SizeMark] {
    let order = (groups ?? []) + marks.map(\.group)
    return marks.enumerated().sorted {
        let (a, b) = (order.firstIndex(of: $0.element.group)!, order.firstIndex(of: $1.element.group)!)
        return a != b ? a < b : $0.offset < $1.offset
    }.map(\.element)
}
