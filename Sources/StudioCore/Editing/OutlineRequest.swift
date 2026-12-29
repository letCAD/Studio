import Foundation

// What the viewer's server asks `c2c outline` about a sketch drawn by rules, `Outline { … }`, as JSON on its input, and what
// that answers, as for a RenameRequest
public struct OutlineRequest: Codable, Sendable {
    // where LetCAD says a side or a rule is written, as `#line` and `#column` count: from 1, the column in UTF-8
    public struct Place: Codable, Sendable, Equatable {
        public var file: String  // without the folder
        public var line, column: Int
        public init(file: String, line: Int, column: Int) { (self.file, self.line, self.column) = (file, line, column) }
    }
    public struct Side: Codable, Sendable {
        public var name, kind: String  // "small end", an "arc"
        public var at: Place
        public init(name: String, kind: String, at: Place) { (self.name, self.kind, self.at) = (name, kind, at) }
    }
    public struct Add: Codable, Sendable {
        public var sides: [Int]  // those the rule is about, from 0, in the order they were picked
        public var names: [String]  // what it calls them, new names among them
        public var rule: String  // `top.parallel(to: base)`
        public init(sides: [Int], names: [String], rule: String) { (self.sides, self.names, self.rule) = (sides, names, rule) }
    }
    public var module: String
    public var code: [RenameRequest.File]
    public var sides: [Side]
    public var rules: [Place?]
    public var add: Add?  // without it the answer only says what the code has

    public init(module: String, code: [RenameRequest.File], sides: [Side], rules: [Place?], add: Add? = nil) {
        (self.module, self.code, self.sides, self.rules, self.add) = (module, code, sides, rules, add)
    }
}

public struct OutlineAnswer: Codable, Sendable, Equatable {
    // a line of the code, with the number on it that can be changed. From 0, the column in UTF-16 as the page counts
    public struct Place: Codable, Sendable, Equatable {
        public var file: String
        public var line: Int
        public var column: Int?
        public var old: String?
        public init(file: String, line: Int, column: Int? = nil, old: String? = nil) {
            (self.file, self.line, self.column, self.old) = (file, line, column, old)
        }
    }
    // of `pipe / 2 + wall`. One that is a name has it, with where that is declared if that's clear
    public struct Piece: Codable, Sendable, Equatable {
        public var text: String
        public var name: String?
        public var at: Place?
        public init(text: String, name: String? = nil, at: Place? = nil) { (self.text, self.name, self.at) = (text, name, at) }
    }
    // what the code has for a size: pieces with a name among them, or only a number
    public struct Size: Codable, Sendable, Equatable {
        public var line: Place  // where it is written
        public var pieces: [Piece]
        public var number: Place?
        public var text: String { pieces.map(\.text).joined() }
        public init(line: Place, pieces: [Piece] = [], number: Place? = nil) { (self.line, self.pieces, self.number) = (line, pieces, number) }
    }
    public struct Side: Codable, Sendable, Equatable {
        public var called: String?  // `base` in `let base = Line("base")`
        public var free: [String]  // else the names it can get, best first: the second is for when another side gets the first
        public var radius: Size?  // the one an arc is made with
        public init(called: String? = nil, free: [String] = [], radius: Size? = nil) { (self.called, self.free, self.radius) = (called, free, radius) }
    }
    public struct Read: Codable, Sendable, Equatable {
        public var sides: [Side]
        public var rules: [Size?]  // across from the side in each rule: `depth` in `base.length == depth`
        public init(sides: [Side], rules: [Size?]) { (self.sides, self.rules) = (sides, rules) }
    }
    // whole lines, which are one step of undo
    public struct Added: Codable, Sendable, Equatable {
        public var file: String
        public var at: Int  // from 0
        public var remove, insert: [String]
        public var shown: Int  // the line of the rule, after it
        public init(file: String, at: Int, remove: [String], insert: [String], shown: Int) {
            (self.file, self.at, self.remove, self.insert, self.shown) = (file, at, remove, insert, shown)
        }
    }
    public var problem: String?  // why not
    public var read: Read?
    public var added: Added?
    public init(problem: String? = nil, read: Read? = nil, added: Added? = nil) { (self.problem, self.read, self.added) = (problem, read, added) }
}
