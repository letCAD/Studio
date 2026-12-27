import Foundation

// Which colour marked in the code (`// code2cad: color part`) paints each part and each layer, and which layer's
// colour each size's slider takes. The viewers keep the marks' values, so a colour picker shows its colour at once.
public struct ColorAssignment: Codable, Sendable, Equatable {
    public var parts: [String: String] = [:]  // part name: the key of the mark that paints it
    public var layers: [String: String] = [:]  // layer label: the mark its swatch changes, its own or the one all its parts share
    public var sizes: [String: String] = [:]  // size key: the layer whose struct declares it, whose colour its slider takes

    public init() {}

    // parts: each part's colour from the report, nil when it has none, and its layer. paints: the parts the last build
    // found painted by letCAD's own colours
    public init(marks: [ColorMark], parts: [(name: String, json: Int?, layer: String)],
                layers: [(label: String, file: String?, find: String?)], sizes: [(key: String, owner: String)], paints: [String: PartPaint] = [:]) {
        func partMark(_ name: String) -> ColorMark? { marks.first { $0.parts.contains { glob($0, name) } } }
        // the struct's `color` or the `.color(…)` that painted it, with what the code says now
        func paintMark(_ name: String) -> ColorMark? {
            guard let paint = paints[name] else { return nil }
            if let owner = paint.owner { return marks.first { $0.isProperty(of: owner) } }
            guard let file = paint.file, let line = paint.line else { return nil }
            // the call at that place, or on that line if the code moved within it since the build
            let calls = marks.filter { $0.call == true && $0.file == file && $0.line == line - 1 }
            return calls.first { $0.key == "\(file):\(line):\(paint.column ?? 0)" }
                ?? calls.first { Int($0.value.dropFirst(), radix: 16) == paint.rgb } ?? calls.first
        }
        // a mark without part names colours the layer whose code is in its struct
        func layerMark(_ layer: (label: String, file: String?, find: String?)) -> ColorMark? {
            guard let file = layer.file else { return nil }
            return marks.first { mark in
                mark.parts.isEmpty && mark.call != true && mark.file == file
                    && (try? Regex("\\b(?:struct|extension)\\s+\(mark.owner)\\b")).map { (layer.find ?? "").contains($0.wordBoundaryKind(.simple)) } == true
            }
        }
        let byLabel = Dictionary(layers.map { ($0.label, $0) }, uniquingKeysWith: { a, _ in a })
        // a colour named for the part, then letCAD's own, then code2cad.json's for the part, then the layer's in the code
        for part in parts {
            let mark = partMark(part.name) ?? paintMark(part.name) ?? (part.json == nil ? byLabel[part.layer].flatMap(layerMark) : nil)
            if let mark { self.parts[part.name] = mark.key }
        }
        for layer in layers {
            let mine = parts.filter { $0.layer == layer.label }
            let keys = mine.map { partMark($0.name)?.key ?? paintMark($0.name)?.key }
            let shared = keys.first.flatMap { first in keys.allSatisfy { $0 == first } ? first : nil }
            // no line of the code to change when each of its parts was given its colour as it was made, `Lid(color: "#c8553d")`
            let given = !mine.isEmpty && mine.indices.allSatisfy { keys[$0] == nil && paints[mine[$0].name] != nil }
            if let key = shared ?? (given ? nil : layerMark(layer)?.key) { self.layers[layer.label] = key }
        }
        // `var diameter` in `struct Battery` is the Battery layer's; sizes of a struct that is no layer's keep the usual colour
        for size in sizes {
            if let layer = layers.first(where: { declared($0.find) == size.owner }) { self.sizes[size.key] = layer.label }
        }
    }

    // the colour a part is painted, 0xRRGGBB: a colour written in the code, then the report's, then its layer's.
    // The Mac app paints with it and the assembly STEP is coloured with it, so CAD shows the parts as the viewer does
    public func color(ofPart name: String, json: Int?, layer: String, marks: [ColorMark], layers: [(label: String, color: Int)]) -> Int {
        if let key = parts[name], let mark = marks.first(where: { $0.key == key }), let rgb = Int(mark.value.dropFirst(), radix: 16) { return rgb }
        return json ?? layers.first { $0.label == layer }?.color ?? 0x8fa6bf
    }
}

// the colour a build gave a part, from letCAD: a struct's `color`, a `.color(…)` call or `.part(_:color:)`
public struct PartPaint: Codable, Sendable, Equatable {
    public var rgb: Int  // 0xRRGGBB
    public var owner: String?  // the struct whose `color` it is, when that is the one its code writes, so a new one there paints it at once

    public var file: String?  // where the `.color(…)` is: its file's name, and the line and column of its "(", from 1
    public var line, column: Int?

    public init(rgb: Int, owner: String? = nil, file: String? = nil, line: Int? = nil, column: Int? = nil) {
        (self.rgb, self.owner, self.file, self.line, self.column) = (rgb, owner, file, line, column)
    }

    // by part name. written: each struct's `color` in the code when it was compiled
    public static func byPart(_ paints: [(String, PartPaint)], written: [String: Int]) -> [String: PartPaint] {
        Dictionary(paints.map { name, paint in
            var p = paint
            if let owner = p.owner, written[owner] != p.rgb { p.owner = nil }
            return (name, p)
        }, uniquingKeysWith: { a, _ in a })
    }
}

nonisolated(unsafe) private let declaration = /^(?:struct|extension|class|enum)\s+(\w+)/

private func declared(_ find: String?) -> String? {
    find?.firstMatch(of: declaration).map { String($0.1) }
}

// a part name against a pattern of code2cad.json, where * matches anything
public func glob(_ pattern: String, _ name: String) -> Bool {
    let parts = pattern.components(separatedBy: "*")
    guard parts.count > 1 else { return pattern == name }
    guard name.hasPrefix(parts[0]) else { return false }
    var rest = name.dropFirst(parts[0].count)
    for middle in parts.dropFirst().dropLast() {
        guard let found = rest.range(of: middle) else { return false }
        rest = rest[found.upperBound...]
    }
    return rest.hasSuffix(parts.last!) && rest.count >= parts.last!.count
}
