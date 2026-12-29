import Foundation

// A sketch drawn on a flat face and extruded: `.extrude(on: .top, h: bossHeight) { Circle(d: 12).at(x: 8) }` or `.cut(…)` at the
// end of the body of the struct that makes the part, like the holes of HoleEdit. A face that isn't on the outside of the part is
// named by a rule, `.extrude(onFace: .facing(.top).at(.bottom), h: 4)`
public enum SketchEdit {
    public typealias Side = HoleEdit.Hole.Side

    public struct Shape: Codable, Sendable {
        public enum Kind: String, Codable, Sendable { case rectangle, circle, outline }
        public struct Segment: Codable, Sendable {
            public var to: [Double]
            public var through: [Double]?  // an arc's
            public init(to: [Double], through: [Double]? = nil) { (self.to, self.through) = (to, through) }
        }
        public var kind: Kind
        public var x = 0.0, y = 0.0  // the middle of a rectangle or a circle, where an outline starts
        public var width: Double?, height: Double?  // the diameter of a circle in `width`
        public var segments: [Segment]?
        public var holes: [Shape]?

        public init(_ kind: Kind, x: Double = 0, y: Double = 0, width: Double? = nil, height: Double? = nil, segments: [Segment]? = nil, holes: [Shape]? = nil) {
            (self.kind, self.x, self.y, self.width, self.height, self.segments, self.holes) = (kind, x, y, width, height, segments, holes)
        }
        private enum Key: CodingKey { case kind, x, y, width, height, segments, holes }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            self.init(try c.decode(Kind.self, forKey: .kind), x: try c.decode(Double.self, forKey: .x), y: try c.decode(Double.self, forKey: .y),
                      width: try c.decodeIfPresent(Double.self, forKey: .width), height: try c.decodeIfPresent(Double.self, forKey: .height),
                      segments: try c.decodeIfPresent([Segment].self, forKey: .segments), holes: try c.decodeIfPresent([Shape].self, forKey: .holes))
        }
    }

    // where it is drawn: a side of the part's box, a cut also some way in from it, or the one flat face a rule takes
    public struct Place: Codable, Sendable {
        public var side: Side?
        public var start: Double?
        public var facing: [Double]?  // with neither a side nor this, the only sloped face
        public var looks: Side?  // instead of `facing`, for a face that looks the way of a side
        public var at: [Side]?  // of those faces, the ones furthest that way

        public init(side: Side? = nil, start: Double? = nil, facing: [Double]? = nil, looks: Side? = nil, at: [Side]? = nil) {
            (self.side, self.start, self.facing, self.looks, self.at) = (side, start, facing, looks, at)
        }

        func code() -> String {
            if let side { return "on: .\(side.rawValue)\(start.map { ", start: \(number($0))" } ?? "")" }
            let rule = looks.map { ".facing(.\($0.rawValue))" } ?? facing.map { ".facing([\($0.map { SketchEdit.number($0, 4) }.joined(separator: ", "))])" } ?? ".sloped"
            return "onFace: \(rule)\((at ?? []).map { ".at(.\($0.rawValue))" }.joined())"
        }
    }

    public struct Drawing: Codable, Sendable {
        public enum Way: String, Codable, Sendable { case add, cut }
        public var way: Way
        public var place: Place
        public var size: Double?  // how high, or how deep. Without one a cut goes through everything
        public var hollows = false  // a cut without a depth could stop after a wall, so it says `.all`
        public var variable = true  // the sizes get names and sliders
        public var shapes: [Shape]

        public init(_ way: Way, on place: Place, size: Double?, hollows: Bool = false, variable: Bool = true, _ shapes: [Shape]) {
            (self.way, self.place, self.size, self.hollows, self.variable, self.shapes) = (way, place, size, hollows, variable, shapes)
        }
    }

    public static func edits(_ drawing: Drawing, to owner: String, in files: [(path: String, text: String)]) throws -> (edits: [FileEdit], file: String, find: String) {
        try check(drawing)
        // Windows' line ends are put back at the end
        let windows = Set(files.filter { $0.text.contains("\r\n") && !$0.text.replacing("\r\n", with: "").contains("\n") }.map(\.path)), written = files
        let files = files.map { (path: $0.path, text: windows.contains($0.path) ? $0.text.replacing("\r\n", with: "\n") : $0.text) }
        let refusal = ConfigError("The body of \(owner) isn't one solid with its modifiers, draw it in the code")
        let found = files.flatMap { file in EdgeEdit.chains(file.text).filter { $0.owner == owner }.map { (file, $0) } }
        guard found.count == 1 else { throw refusal }
        let (home, chain) = found[0]

        // one change after the other, each made from the texts with those before it
        var now = files
        func change(_ path: String, _ change: FileEdit.Change) throws {
            guard let i = now.firstIndex(where: { $0.path == path }), let data = FileEdit.replace([change], in: Data(now[i].text.utf8)) else { throw refusal }
            now[i].text = String(decoding: data, as: UTF8.self)
        }

        var names = Names(on: drawing.variable, cuts: drawing.way == .cut, through: drawing.size == nil, owner: owner)
        var lines = drawing.shapes.map { code($0, &names, now) }
        let size = drawing.size.map { names.name("\(drawing.way == .add ? "Height" : "Depth")", $0, now) }
        let header = switch drawing.way {
        case .add: ".extrude(\(drawing.place.code()), h: \(size ?? "1"))"
        case .cut: ".cut(\(drawing.place.code())\(size.map { ", depth: \(drawing.variable ? ".mm(\($0))" : $0)" } ?? (drawing.hollows ? ", depth: .all" : "")))"
        }
        let short = lines.count == 1 && !lines[0].contains("\n") && header.count + lines[0].count < 100
        if !short { lines = lines.map { $0.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n") } }
        let call = short ? "\(header) { \(lines[0]) }" : "\(header) {\n\(lines.joined(separator: "\n"))\n}"

        // `{ Box(20) }` gets lines of its own when the call has some, or makes it long
        let body = home.text.slice(utf16: chain.open, chain.close + 1)
        if !body.contains(where: \.isNewline), !short || body.count + call.count > 100 {
            let before = home.text.slice(utf16: 0, chain.open), indent = before.split(separator: "\n", omittingEmptySubsequences: false).last?.prefix { $0 == " " || $0 == "\t" } ?? ""
            let inside = body.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            try change(home.path, .init(at: before.utf8.count, old: body, new: "{\n\(indent)    \(inside)\n\(indent)}"))
        }
        guard var added = EdgeEdit.add(call, to: owner, in: now) else { throw refusal }
        let lead = added.change.new.prefix { $0.isNewline || $0 == " " || $0 == "\t" }, indent = lead.filter { !$0.isNewline }
        added.change.new = lead + String(added.change.new.dropFirst(lead.count)).replacing("\n", with: "\n" + indent)
        try change(added.file, added.change)

        for (name, value) in names.made {
            guard let size = EdgeEdit.declare(name, number(value), EdgeEdit.range(value, 1, nil), in: owner, now) else {
                throw ConfigError("There is no clear place for a size in \(owner). Untick Variables to write the numbers themselves")
            }
            try change(size.file, size.change)
        }
        now = now.map { ($0.path, windows.contains($0.path) ? $0.text.replacing("\n", with: "\r\n") : $0.text) }
        let edits = zip(written, now).filter { $0.text != $1.text }.map { FileEdit(file: $0.path, text: $0.text, changes: [difference($0.text, $1.text)]) }
        return (edits, home.path, call.split(separator: "\n").first.map(String.init) ?? call)
    }

    // MARK: - its code

    // bossWidth, bossDiameter, bossHeight for what is added, pocket… for what is cut, and cutout… right through. Shapes that are as
    // large share a name, so a row of holes has one slider
    private struct Names {
        let on: Bool, base: String, owner: String
        var made: [(name: String, value: Double)] = [], kinds: [String: String] = [:]
        init(on: Bool, cuts: Bool, through: Bool, owner: String) { (self.on, base, self.owner) = (on, !cuts ? "boss" : through ? "cutout" : "pocket", owner) }

        mutating func name(_ what: String, _ value: Double, _ files: [(path: String, text: String)]) -> String {
            guard on else { return number(value) }
            let key = "\(what) \(number(value))"
            if let known = kinds[key] { return known }
            var name = base + what, count = 1
            while EdgeEdit.free(name, in: owner, files) != name || made.contains(where: { $0.name == name }) { count += 1; name = "\(base)\(what)\(count)" }
            made.append((name, value))
            kinds[key] = name
            return name
        }
    }

    private static func code(_ shape: Shape, _ names: inout Names, _ files: [(path: String, text: String)]) -> String {
        var code: String
        switch shape.kind {
        case .circle: code = "Circle(d: \(names.name("Diameter", shape.width ?? 0, files)))" + at(shape)
        case .rectangle: code = "Rectangle(\(names.name("Width", shape.width ?? 0, files)), \(names.name("Length", shape.height ?? 0, files)))" + at(shape)
        case .outline: code = outline(shape)
        }
        guard let holes = shape.holes, !holes.isEmpty else { return code }
        let inside = holes.map { self.code($0, &names, files) }
        if inside.count == 1, !(code + inside[0]).contains("\n"), code.count + inside[0].count < 70 { return "\(code).subtracting { \(inside[0]) }" }
        let lines = inside.flatMap { $0.split(separator: "\n") }.map { "    " + $0 }.joined(separator: "\n")
        code += code.contains("\n") ? "\n.subtracting {" : ".subtracting {"
        return "\(code)\n\(lines)\n}"
    }

    private static func at(_ shape: Shape) -> String {
        let at = [("x", shape.x), ("y", shape.y)].map { ($0, number($1)) }.filter { $0.1 != "0" }.map { "\($0): \($1)" }
        return at.isEmpty ? "" : ".at(\(at.joined(separator: ", ")))"
    }

    // `Outline([[0, 0], [10, 0], [10, 5]])`, or from side to side when it has arcs. letCAD closes it with a straight line
    private static func outline(_ shape: Shape) -> String {
        func point(_ p: [Double]) -> String { "[\(number(p[0])), \(number(p[1]))]" }
        var segments = shape.segments ?? []
        let start = point([shape.x, shape.y])
        if let last = segments.last, last.through == nil, point(last.to) == start { segments.removeLast() }
        func wrapped(_ open: String, _ parts: [String], _ close: String) -> String {
            let line = open + parts.joined(separator: ", ") + close
            return line.count <= 90 ? line : "\(open)\n\(parts.map { "    " + $0 }.joined(separator: ",\n"))\n\(close)"
        }
        guard segments.contains(where: { $0.through != nil }) else { return wrapped("Outline([", [start] + segments.map { point($0.to) }, "])") }
        return wrapped("Outline(", ["from: \(start)"] + segments.map { s in s.through.map { ".arc(through: \(point($0)), to: \(point(s.to)))" } ?? ".line(to: \(point(s.to)))" }, ")")
    }

    static func number(_ value: Double, _ digits: Int = 3) -> String {
        let scale = digits == 4 ? 10_000.0 : 1000, v = (value * scale).rounded() / scale
        return v == v.rounded() ? "\(Int(v))" : "\(v)"
    }

    // the page is another program, so nothing of it is taken for granted
    private static func check(_ drawing: Drawing) throws {
        func fits(_ values: [Double]) -> Bool { values.allSatisfy { $0.isFinite && abs($0) < 10_000 } }
        func good(_ shape: Shape, _ depth: Int) -> Bool {
            guard depth < 2, fits([shape.x, shape.y]), (shape.holes ?? []).allSatisfy({ good($0, depth + 1) }) else { return false }
            func isSize(_ v: Double?) -> Bool { v.map { $0 > 0 && $0 < 10_000 && number($0) != "0" } ?? false }
            switch shape.kind {
            case .circle: return isSize(shape.width)
            case .rectangle: return isSize(shape.width) && isSize(shape.height)
            case .outline:
                let segments = shape.segments ?? []
                return segments.count > 1 && segments.count < 1000 && segments.allSatisfy { $0.to.count == 2 && fits($0.to) && ($0.through.map { $0.count == 2 && fits($0) } ?? true) }
            }
        }
        guard !drawing.shapes.isEmpty else { throw ConfigError("Draw something first") }
        guard drawing.shapes.allSatisfy({ good($0, 0) }) else { throw ConfigError("A shape of the sketch has no size, or is too far away") }
        if let size = drawing.size { guard size.isFinite, number(size) != "0", size > 0, size < 10_000 else { throw ConfigError("Give a \(drawing.way == .add ? "height" : "depth") above 0 mm") } }
        guard drawing.way == .cut || drawing.size != nil else { throw ConfigError("Give a height above 0 mm") }
        guard drawing.place.start == nil || (drawing.way == .cut && drawing.place.side != nil && fits([drawing.place.start!])) else { throw ConfigError("Only a cut can start inside the part") }
        if let facing = drawing.place.facing { guard facing.count == 3, fits(facing), facing.contains(where: { number($0) != "0" }) else { throw ConfigError("The way the face looks isn't known") } }
    }

    // from the first character that differs to the last
    static func difference(_ old: String, _ new: String) -> FileEdit.Change {
        let (a, b) = (Array(old.unicodeScalars), Array(new.unicodeScalars))
        var from = 0, back = 0
        while from < min(a.count, b.count), a[from] == b[from] { from += 1 }
        while back < min(a.count, b.count) - from, a[a.count - 1 - back] == b[b.count - 1 - back] { back += 1 }
        func text(_ s: ArraySlice<Unicode.Scalar>) -> String { var out = String.UnicodeScalarView(); out.append(contentsOf: s); return String(out) }
        return .init(at: text(a[..<from]).utf8.count, old: text(a[from..<(a.count - back)]), new: text(b[from..<(b.count - back)]))
    }
}
