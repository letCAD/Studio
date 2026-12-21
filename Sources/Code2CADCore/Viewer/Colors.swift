import Foundation

// Which colour marked in the code (`// code2cad: color part`) paints each part and each layer, and which layer's
// colour each size's slider takes. The viewers keep the marks' values, so a colour picker shows its colour at once.
public struct ColorAssignment: Codable, Sendable, Equatable {
    public var parts: [String: String] = [:]  // part name: the key of the mark that paints it
    public var layers: [String: String] = [:]  // layer label: the mark its swatch changes, its own or the one all its parts share
    public var sizes: [String: String] = [:]  // size key: the layer whose struct declares it, whose colour its slider takes

    public init() {}

    // parts: each part's colour from code2cad.json, nil when it has none, and its layer
    public init(marks: [ColorMark], parts: [(name: String, json: Int?, layer: String)],
                layers: [(label: String, file: String?, find: String?)], sizes: [(key: String, owner: String)]) {
        func partMark(_ name: String) -> ColorMark? { marks.first { $0.parts.contains { glob($0, name) } } }
        // a mark without part names colours the layer whose code is in its struct
        func layerMark(_ layer: (label: String, file: String?, find: String?)) -> ColorMark? {
            guard let file = layer.file else { return nil }
            return marks.first { mark in
                mark.parts.isEmpty && mark.file == file
                    && (try? Regex("\\b(?:struct|extension)\\s+\(mark.owner)\\b")).map { (layer.find ?? "").contains($0.wordBoundaryKind(.simple)) } == true
            }
        }
        let byLabel = Dictionary(layers.map { ($0.label, $0) }, uniquingKeysWith: { a, _ in a })
        // a colour named for the part, then code2cad.json's for the part, then the layer's in the code
        for part in parts {
            let mark = partMark(part.name) ?? (part.json == nil ? byLabel[part.layer].flatMap(layerMark) : nil)
            if let mark { self.parts[part.name] = mark.key }
        }
        for layer in layers {
            let mine = parts.filter { $0.layer == layer.label }.map { partMark($0.name)?.key }
            let shared = mine.first.flatMap { first in mine.allSatisfy { $0 == first } ? first : nil }
            if let key = layerMark(layer)?.key ?? shared { self.layers[layer.label] = key }
        }
        // `var diameter` in `struct Battery` is the Battery layer's; sizes of a struct that is no layer's keep the usual colour
        for size in sizes {
            if let layer = layers.first(where: { declared($0.find) == size.owner }) { self.sizes[size.key] = layer.label }
        }
    }

    // the colour a part is painted, 0xRRGGBB: a colour marked in the code, then code2cad.json's, then its layer's.
    // The Mac app paints with it and the assembly STEP is coloured with it, so CAD shows the parts as the viewer does
    public func color(ofPart name: String, json: Int?, layer: String, marks: [ColorMark], layers: [(label: String, color: Int)]) -> Int {
        if let key = parts[name], let mark = marks.first(where: { $0.key == key }), let rgb = Int(mark.value.dropFirst(), radix: 16) { return rgb }
        return json ?? layers.first { $0.label == layer }?.color ?? 0x8fa6bf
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
