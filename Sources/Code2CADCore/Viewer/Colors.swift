import Foundation

// Which colour marked in the code (`// code2cad: color part`) paints each part and each layer, and which layer's
// colour each size's slider takes. The viewers keep the marks' values, so a colour picker shows its colour at once.
public struct ColorAssignment: Codable, Sendable, Equatable {
    public var parts: [String: String] = [:]  // part name: the key of the mark that paints it
    public var layers: [String: String] = [:]  // layer label: the mark its swatch changes, its own or the one all its parts share
    public var sizes: [String: String] = [:]  // size key: the layer whose struct declares it, whose colour its slider takes

    public init() {}

    // parts: each part's colour from the report, nil when it has none, and its layer. code: the parts a build found
    // painted by Shapes' `.color("#…")`, and where
    public init(marks: [ColorMark], parts: [(name: String, json: Int?, layer: String)],
                layers: [(label: String, file: String?, find: String?)], sizes: [(key: String, owner: String)], code: [String: CodeColor] = [:]) {
        func partMark(_ name: String) -> ColorMark? { marks.first { $0.parts.contains { glob($0, name) } } }
        // the call at that place, or on that line if the code moved within it since the build
        func callMark(_ name: String) -> ColorMark? {
            guard let at = code[name], let file = at.file, let line = at.line else { return nil }
            let calls = marks.filter { $0.call == true && $0.file == file && $0.line == line - 1 }
            return calls.first { $0.key == "\(file):\(line):\(at.column ?? 0)" }
                ?? calls.first { Int($0.value.dropFirst(), radix: 16) == at.rgb } ?? calls.first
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
        // a colour named for the part, then its `.color(…)`, then code2cad.json's for the part, then the layer's in the code
        for part in parts {
            let mark = partMark(part.name) ?? callMark(part.name) ?? (part.json == nil ? byLabel[part.layer].flatMap(layerMark) : nil)
            if let mark { self.parts[part.name] = mark.key }
        }
        for layer in layers {
            let mine = parts.filter { $0.layer == layer.label }.map { self.parts[$0.name] }
            let shared = mine.first.flatMap { first in mine.allSatisfy { $0 == first } ? first : nil }
            if let key = layerMark(layer)?.key ?? shared { self.layers[layer.label] = key }
        }
        // `var diameter` in `struct Battery` is the Battery layer's; sizes of a struct that is no layer's keep the usual colour
        for size in sizes {
            if let layer = layers.first(where: { declared($0.find) == size.owner }) { self.sizes[size.key] = layer.label }
        }
    }
}

// a part's colour from the code of a model written with Shapes: `.part(_:color:)`, or `.color("#…")` and where it is
public struct CodeColor: Codable, Sendable, Equatable {
    public var rgb: Int
    public var file: String?  // the file's name, nil for `.part(_:color:)`
    public var line, column: Int?  // of the call's "(", from 1

    public init(rgb: Int, file: String? = nil, line: Int? = nil, column: Int? = nil) {
        (self.rgb, self.file, self.line, self.column) = (rgb, file, line, column)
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
