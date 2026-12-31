import Foundation

// A hole or a cutout placed by clicking the model: `.cut(on: .front) { Circle(d: 5).at(x: 10) }` at the end of the body of the
// struct that makes the part, like the chamfers of EdgeEdit. Right after a cut that says the same, it goes in that one
public enum HoleEdit {
    public struct Hole: Codable, Sendable {
        public enum Kind: String, Codable, Sendable { case circle, screw, usbc, slot, rectangle }
        public enum Side: String, Codable, Sendable { case top, bottom, front, back, left, right }
        public enum Origin: String, Codable, Sendable { case center, top, bottom, left, right }
        public enum Depth: Codable, Sendable, Equatable { case usual, all, mm(Double) }

        public var kind: Kind
        public var side: Side
        public var from = Origin.center
        public var x = 0.0, y = 0.0
        public var width: Double  // the diameter of a round one
        public var height: Double?
        public var screw: Double?  // 3 for an M3
        public var upright = false  // turned a quarter
        public var depth = Depth.usual  // what `cut(on:)` does without one: the wall a hollow made, or right through
        public var variable = false  // a round one's size gets a name and a slider

        public init(_ kind: Kind, on side: Side, width: Double) { (self.kind, self.side, self.width) = (kind, side, width) }

        private enum Key: CodingKey { case kind, side, from, x, y, width, height, screw, upright, depth, all, variable }
        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Key.self)
            self.init(try c.decode(Kind.self, forKey: .kind), on: try c.decode(Side.self, forKey: .side), width: try c.decode(Double.self, forKey: .width))
            from = try c.decode(Origin.self, forKey: .from)
            (x, y) = (try c.decode(Double.self, forKey: .x), try c.decode(Double.self, forKey: .y))
            (height, screw) = (try c.decodeIfPresent(Double.self, forKey: .height), try c.decodeIfPresent(Double.self, forKey: .screw))
            (upright, variable) = (try c.decodeIfPresent(Bool.self, forKey: .upright) ?? false, try c.decodeIfPresent(Bool.self, forKey: .variable) ?? false)
            depth = try c.decodeIfPresent(Double.self, forKey: .depth).map { .mm($0) } ?? (try c.decodeIfPresent(Bool.self, forKey: .all) == true ? .all : .usual)
        }

        public func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            try c.encode(kind, forKey: .kind)
            try c.encode(side, forKey: .side)
            try c.encode(from, forKey: .from)
            for (key, value) in [(Key.x, x), (.y, y), (.width, width)] { try c.encode(value, forKey: key) }
            for (key, value) in [(Key.height, height), (.screw, screw)] { try c.encodeIfPresent(value, forKey: key) }
            for (key, value) in [(Key.upright, upright), (.variable, variable), (.all, depth == .all)] { try c.encode(value, forKey: key) }
            if case .mm(let mm) = depth { try c.encode(mm, forKey: .depth) }
        }
    }

    // what of the code matters for placing one
    public struct Look: Codable, Sendable, Equatable {
        public var hollow = false  // a cut without a depth stops after the wall
        public var hollows = false  // it may: there is a hollow in the struct, or in one it is made with
        public var turns = false  // a part may not stand as its code makes it
        public var mirrors = false
    }

    public static func look(_ owner: String, after place: StepEdit.Place? = nil, in files: [(path: String, text: String)]) throws -> Look {
        let hollow = try place.map { try StepEdit.steps(owner, to: $0, in: files).done.contains(where: StepEdit.isHollow) }
            ?? chain(of: owner, in: files).chain.links.contains { $0.name == "hollow" }
        let clean = files.map { EdgeEdit.masked($0.text) }
        func has(_ words: some RegexComponent) -> Bool { clean.contains { $0.contains(words) } }
        return Look(hollow: hollow, hollows: hollows(owner, clean),
                    turns: has(/\.(?:rotated|mirrored|repeated|placed)\b/), mirrors: has(/\.mirrored\b/))
    }

    private static func hollows(_ owner: String, _ files: [String]) -> Bool {
        let types = files.flatMap { text in EdgeEdit.types(text).filter { $0.close > $0.open }.map { (name: $0.name, code: text.slice(utf16: $0.open, $0.close)) } }
        var seen: Set<String> = [], next = [owner]
        while let name = next.popLast() {
            guard seen.insert(name).inserted else { continue }
            for type in types where type.name == name {
                if type.code.contains(/\.hollow\b/) { return true }
                next += type.code.matches(of: /\b[A-Z]\w*/).map { String($0.0) }
            }
        }
        return false
    }

    private static func chain(of owner: String, in files: [(path: String, text: String)]) throws -> (file: (path: String, text: String), chain: EdgeEdit.Chain) {
        let found = files.flatMap { file in EdgeEdit.chains(file.text).filter { $0.owner == owner }.map { (file, $0) } }
        guard found.count == 1 else { throw ConfigError("The body of \(owner) isn't one solid with its modifiers, cut it in the code") }
        return found[0]
    }

    // package: Package.swift, which gets letCAD's Parts for a screw or a connector. Where it can't, the hole's size is written in mm
    public static func edits(_ hole: Hole, to owner: String, after place: StepEdit.Place? = nil, in files: [(path: String, text: String)], package: (path: String, text: String)?, hasParts: Bool) throws -> (edits: [FileEdit], file: String, find: String) {
        var sizes = [hole.width] + [hole.height, hole.screw].compactMap { $0 }
        if case .mm(let depth) = hole.depth { sizes.append(depth) }
        guard sizes.allSatisfy({ $0 > 0 && $0 < 10_000 }) else { throw ConfigError("The sizes have to be above 0 mm") }
        guard abs(hole.x) < 10_000, abs(hole.y) < 10_000 else { throw ConfigError("That place is too far away") }
        // after a step it is always one of its own
        let end = try place == nil ? chain(of: owner, in: files) : nil
        let path = try end?.file.path ?? StepEdit.steps(owner, to: place!, in: files).body.file
        let file = files.first { $0.path == path }!

        let wantsParts = hole.kind == .usbc || hole.kind == .screw
        let linked = wantsParts && !hasParts ? package.flatMap(linkingParts) : nil
        let usesParts = wantsParts && (hasParts || linked != nil)
        let name = hole.kind == .circle && hole.variable ? EdgeEdit.free("hole", in: owner, files) : nil
        let profile = profile(hole, name: name, usesParts: usesParts)

        var changes: [FileEdit.Change], find = profile
        if let end, let inside = adding(profile, to: header(hole), at: end.chain, in: file.text) {
            changes = [inside]
        } else {
            find = "\(header(hole)) { \(profile) }"
            guard let new = try place.map({ try StepEdit.add(find, to: owner, after: $0, in: files) }) ?? EdgeEdit.add(find, to: owner, in: files) else { throw ConfigError("The body of \(owner) isn't one solid with its modifiers, cut it in the code") }
            changes = [new.change]
        }
        var others: [String: [FileEdit.Change]] = [:]
        if let name {
            guard let size = EdgeEdit.declare(name, number(hole.width), EdgeEdit.range(hole.width, 1, nil), in: owner, files) else {
                throw ConfigError("There is no clear place for a size in \(owner). Untick Variable to write the number itself")
            }
            if size.file == file.path { changes.append(size.change) } else { others[size.file] = [size.change] }
        }
        if usesParts, let brings = importingParts(file.text) { changes.append(brings) }
        others[file.path] = changes
        let edits = files.compactMap { file in others[file.path].map { FileEdit(file: file.path, text: file.text, changes: $0) } }
        return (edits + [linked].compactMap { $0 }, file.path, find)
    }

    // `import Parts` brings LetCAD with it; nil when it's there
    public static func importingParts(_ text: String) -> FileEdit.Change? {
        guard !text.contains(/(?m)^\s*import\s+Parts\b/), let line = text.firstMatch(of: /(?m)^\s*(?:@\w+\s+)*import\s+(LetCAD)\b/) else { return nil }
        return .init(at: text[..<line.1.startIndex].utf8.count, old: "LetCAD", new: "Parts")
    }

    // nil when it isn't clear where: several models, or a package that isn't written as Studio writes one
    public static func linkingParts(_ package: (path: String, text: String)) -> FileEdit? {
        let found = package.text.matches(of: /\.product\(\s*name:\s*"LetCAD"\s*,\s*package:\s*"letCAD"\s*\)/)
        guard found.count == 1 else { return nil }
        return FileEdit(file: package.path, text: package.text, changes: [.init(at: package.text[..<found[0].range.upperBound].utf8.count, old: "", new: ", .product(name: \"Parts\", package: \"letCAD\")")])
    }

    // MARK: - its code

    static func header(_ hole: Hole) -> String {
        let depth = switch hole.depth {
        case .usual: ""
        case .all: ", depth: .all"
        case .mm(let depth): ", depth: \(number(depth))"
        }
        return ".cut(on: .\(hole.side.rawValue)\(hole.from == .center ? "" : ", from: .\(hole.from.rawValue)")\(depth))"
    }

    static func profile(_ hole: Hole, name: String?, usesParts: Bool) -> String {
        let width = number(hole.width), height = number(hole.height ?? hole.width)
        var code = switch hole.kind {
        case .circle: "Circle(d: \(name ?? width))"
        case .screw: usesParts && hole.screw != nil ? "Circle(d: Metric.m\(number(hole.screw!).replacing(".", with: "_")).clearance())" : "Circle(d: \(width))"
        case .usbc: usesParts ? "USBC.cutout()" : "Slot(\(width), \(height))"
        case .slot: "Slot(\(width), \(height))"
        case .rectangle: "Rectangle(\(width), \(height))"
        }
        if hole.upright, hole.kind == .usbc || hole.kind == .slot { code += ".rotated(90)" }
        let at = [("x", hole.x), ("y", hole.y)].map { ($0, number($1)) }.filter { $0.1 != "0" }.map { "\($0): \($1)" }
        return at.isEmpty ? code : code + ".at(\(at.joined(separator: ", ")))"
    }

    static func number(_ value: Double) -> String {
        let v = (value * 1000).rounded() / 1000
        return v == v.rounded() ? "\(Int(v))" : "\(v)"
    }

    // on a line of its own at the end of the cut the body ends with, when that has the same header
    private static func adding(_ profile: String, to header: String, at chain: EdgeEdit.Chain, in text: String) -> FileEdit.Change? {
        var links = chain.links[...], end = chain.end
        while let last = links.last, ["color", "material"].contains(last.name) { end = last.dot; links.removeLast() }
        guard let cut = links.last, cut.name == "cut" else { return nil }
        let clean = EdgeEdit.masked(text), units = Units(clean)
        func blank(_ i: Int) -> Bool { units.is(i, " ") || units.is(i, "\t") || units.is(i, "\n") || units.is(i, "\r") }
        guard let open = (cut.dot..<end).first(where: { units.is($0, "{") }) else { return nil }
        let close = EdgeRules.closing(units, open)
        guard close > open, close < end, (close + 1..<end).allSatisfy(blank),
              text.slice(utf16: cut.dot, open).trimmingCharacters(in: .whitespaces) == header else { return nil }
        guard let last = (open + 1..<close).last(where: { !blank($0) }), let first = (open + 1..<close).first(where: { !blank($0) }) else { return nil }
        func indent(_ i: Int) -> String {
            var from = i
            while from > 0, !units.is(from - 1, "\n") { from -= 1 }
            var to = from
            while units.is(to, " ") || units.is(to, "\t") { to += 1 }
            return text.slice(utf16: from, to)
        }
        let line = text.contains("\r\n") ? "\r\n" : "\n"
        func change(_ from: Int, _ to: Int, _ new: String) -> FileEdit.Change {
            .init(at: text.slice(utf16: 0, from).utf8.count, old: text.slice(utf16: from, to), new: new)
        }
        if text.slice(utf16: open, close).contains(where: \.isNewline) {
            // after the last one with its comment
            var at = last + 1
            while at < close, !units.is(at, "\n"), !units.is(at, "\r") { at += 1 }
            guard at < close, !text.slice(utf16: open + 1, first).contains("/*") else { return nil }
            return change(at, at, line + indent(last) + profile)
        }
        let outer = indent(open)
        let inside = text.slice(utf16: open + 1, close).trimmingCharacters(in: .whitespaces)
        return change(open + 1, close, "\(line)\(outer)    \(inside)\(line)\(outer)    \(profile)\(line)\(outer)")
    }
}
