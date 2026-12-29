import Foundation

// A face pulled out or pushed in on the model. Most faces follow a number: one with a name, which the viewer changes as a slider
// would, or one written where it is used, such as the 20 of `Box(60, 40, 20)`, which is found here. A flat face can also go alone,
// with its outline: `.extrude(on: .top, h: 5) { Rectangle(60, 40) }` or `.cut(on: .top, depth: 5) { … }` at the end of the body of
// the struct that makes the part
public enum PushPullEdit {
    // MARK: - the numbers written in the code

    public struct Number: Codable, Sendable, Equatable {
        public var key: String  // "number:Cover.swift:12:20", where it is, for what it changes
        public var name: String  // what letCAD calls it there, as `height`
        public var file: String
        public var line, column: Int  // of its first digit, from 0, in UTF-16 like the page counts
        public var text: String  // without its sign
        public var near: Bool  // on the line that made the face
    }

    // Those that may move a face made on that line (from 1), or somewhere in the struct when it isn't known: the nearest first
    public static func numbers(file: String?, line: Int?, owner: String, in files: [(path: String, text: String)]) -> [Number] {
        let all = VariableEdit.sizes(in: files).map { size in
            (owner: size.owner, number: Number(key: key(size.place), name: size.name, file: size.place.file, line: size.place.line, column: size.place.column, text: size.text,
                                               near: size.place.file == file && size.place.line + 1 == line))
        }
        // the struct of that line, which can be another one that the part is made with
        let owner = all.first { $0.number.near }?.owner ?? files.first { $0.path == file }.flatMap { type(at: line ?? 0, in: $0.text) } ?? owner
        func far(_ number: Number) -> Int { number.file == file ? abs(number.line + 1 - (line ?? 0)) : .max }
        return Array(all.filter { $0.owner == owner }.map(\.number).enumerated().sorted { (far($0.element), $0.offset) < (far($1.element), $1.offset) }.map(\.element).prefix(12))
    }

    private static func key(_ place: VariableEdit.Place) -> String { "number:\(place.file):\(place.line):\(place.column)" }

    private static func type(at line: Int, in text: String) -> String? {
        let clean = EdgeEdit.masked(text), at = clean.components(separatedBy: "\n").prefix(max(0, line - 1)).reduce(0) { $0 + $1.utf16.count + 1 }
        return EdgeEdit.types(clean).filter { $0.open <= at && $0.close >= at }.max { $0.open < $1.open }?.name
    }

    // the code with numbers close to it, to see what it changes, and by how much each is more
    public static func nudged(_ key: String, in texts: [String: String]) -> [(file: String, text: String, by: Double)] {
        guard let found = key.wholeMatch(of: /number:(.+):(\d+):(\d+)/), let line = Int(found.2), let column = Int(found.3) else { return [] }
        let file = String(found.1), place = VariableEdit.Place(file: file, line: line, column: column)
        guard let text = texts[file], let size = VariableEdit.sizes(in: [(file, text)]).first(where: { $0.place == place }), let value = Double(size.text) else { return [] }
        let mark = ConstantMark(key: key, field: size.name, file: file, group: size.owner, label: size.name, value: value, line: line)
        return mark.nudged().compactMap { number in
            var lines = text.components(separatedBy: "\n")
            let units = Array(lines[line].utf16), end = column + size.text.utf16.count
            guard end <= units.count else { return nil }
            lines[line] = String(decoding: units[..<column], as: UTF16.self) + number + String(decoding: units[end...], as: UTF16.self)
            return (file, lines.joined(separator: "\n"), (Double(number) ?? value) - value)
        }
    }

    // MARK: - a flat face alone

    public struct Face: Codable, Sendable {
        public typealias Side = HoleEdit.Hole.Side
        // its outline or that of an opening in it, seen from outside and measured from the middle
        public struct Shape: Codable, Sendable {
            public enum Kind: String, Codable, Sendable { case circle, rectangle, slot, corners, path }
            public var kind: Kind
            public var x, y, width, height: Double  // 0 for those it hasn't
            public var radius: Double?  // of a rectangle's corners
            public var upright: Bool?  // a slot turned a quarter
            public var points: [[Double]]?  // of the corners, with x and y in them already. Of a path its start, then for each step where it goes to, after a point on the way for an arc
            public var radii: [Double]?  // of the corners, 0 for a sharp one
            public var arcs: [Bool]?  // the steps of a path that are

            public init(from decoder: any Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                func number(_ key: CodingKeys) throws -> Double { try c.decodeIfPresent(Double.self, forKey: key) ?? 0 }
                kind = try c.decode(Kind.self, forKey: .kind)
                (x, y, width, height) = (try number(.x), try number(.y), try number(.width), try number(.height))
                (radius, upright) = (try c.decodeIfPresent(Double.self, forKey: .radius), try c.decodeIfPresent(Bool.self, forKey: .upright))
                radii = try c.decodeIfPresent([Double].self, forKey: .radii)
                (points, arcs) = (try c.decodeIfPresent([[Double]].self, forKey: .points), try c.decodeIfPresent([Bool].self, forKey: .arcs))
            }
        }

        public var by: Double  // mm, out of the solid or into it when it's negative
        public var on: Side?  // in that side of the part, measured from the middle of the side; or else one the rule takes, measured from its own middle:
        public var facing: Side?
        public var sloped: Bool?  // the only one that is
        public var direction: [Double]?
        public var at: Side?  // of those that face that way the furthest there
        public var over: Double?  // or the only one of them larger than that, in mm²
        public var shape: Shape
        public var openings: [Shape]?
    }

    public static func edits(_ face: Face, to owner: String, in files: [(path: String, text: String)]) throws -> (edits: [FileEdit], file: String, find: String) {
        guard abs(face.by) >= 0.001, abs(face.by) < 10_000 else { throw ConfigError("Pull the face out or push it in first") }
        let call = try call(face)
        guard let new = EdgeEdit.add(call, to: owner, in: files), let file = files.first(where: { $0.path == new.file }) else {
            throw ConfigError("The body of \(owner) isn't one solid with its modifiers, change it in the code")
        }
        return ([FileEdit(file: file.path, text: file.text, changes: [new.change])], file.path, call)
    }

    static func call(_ face: Face) throws -> String {
        var place: String
        if let side = face.on {
            place = "on: .\(side.rawValue)"
        } else {
            if face.sloped == true { place = "onFace: .sloped" }
            else if let side = face.facing { place = "onFace: .facing(.\(side.rawValue))" }
            else if let way = face.direction, way.count == 3, way.allSatisfy(\.isFinite) { place = "onFace: .facing([\(way.map(HoleEdit.number).joined(separator: ", "))])" }
            else { throw ConfigError("There is no rule for that face") }
            if let over = face.over, over.isFinite, over > 0 { place += ".and(Faces { $0.area > \(HoleEdit.number(over)) })" }
            if let at = face.at { place += ".at(.\(at.rawValue))" }
        }
        var profile = try code(face.shape)
        if let openings = face.openings, !openings.isEmpty { profile += ".subtracting { \(try openings.map(code).joined(separator: "; ")) }" }
        let far = HoleEdit.number(abs(face.by))
        return face.by > 0 ? ".extrude(\(place), h: \(far)) { \(profile) }" : ".cut(\(place), depth: \(far)) { \(profile) }"
    }

    private static func code(_ shape: Face.Shape) throws -> String {
        let wrong = ConfigError("The outline of that face can't be written")
        let numbers = [shape.x, shape.y, shape.width, shape.height, shape.radius ?? 0] + (shape.radii ?? []) + (shape.points ?? []).flatMap { $0 }
        guard numbers.allSatisfy({ $0.isFinite && abs($0) < 100_000 }) else { throw wrong }
        if shape.kind == .corners || shape.kind == .path {
            guard let points = shape.points, points.count > 2, points.allSatisfy({ $0.count == 2 }) else { throw wrong }
            var code = points.map { "[\(HoleEdit.number($0[0])), \(HoleEdit.number($0[1]))]" }
            if shape.kind == .corners, let radii = shape.radii, radii.contains(where: { $0 > 0 }) {
                guard radii.count == code.count else { throw wrong }
                return "Outline(corners: [\(zip(code, radii).map { "(\($0), r: \(HoleEdit.number($1)))" }.joined(separator: ", "))])"
            }
            if shape.kind == .corners { return "Outline([\(code.joined(separator: ", "))])" }
            guard let arcs = shape.arcs, points.count == 1 + arcs.reduce(0, { $0 + ($1 ? 2 : 1) }) else { throw wrong }
            let start = code.removeFirst()
            var steps = arcs.map { $0 ? ".arc(through: \(code.removeFirst()), to: \(code.removeFirst()))" : ".line(to: \(code.removeFirst()))" }
            if arcs.last == false { steps.removeLast() }  // back to where it starts
            return "Outline(from: \(start), \(steps.joined(separator: ", ")))"
        }
        guard shape.width > 0, shape.kind == .circle || shape.height > 0 else { throw wrong }
        let width = HoleEdit.number(shape.width), height = HoleEdit.number(shape.height)
        var code = switch shape.kind {
        case .circle: "Circle(d: \(width))"
        case .slot: "Slot(\(width), \(height))" + (shape.upright == true ? ".rotated(90)" : "")
        default: "Rectangle(\(width), \(height))" + (shape.radius.map { ".fillet(\(HoleEdit.number($0)))" } ?? "")
        }
        let at = [("x", shape.x), ("y", shape.y)].map { ($0, HoleEdit.number($1)) }.filter { $0.1 != "0" }.map { "\($0): \($1)" }
        if !at.isEmpty { code += ".at(\(at.joined(separator: ", ")))" }
        return code
    }
}
