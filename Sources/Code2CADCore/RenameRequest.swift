import Foundation

// What the viewer's server asks `c2c rename`, as JSON on its input, and what that answers. Only c2c has the Swift parser,
// see Code2CADEditing
public struct RenameRequest: Codable, Sendable {
    public struct File: Codable, Sendable {
        public var path, text: String  // the path from the package's folder
        public init(path: String, text: String) { (self.path, self.text) = (path, text) }
    }
    public struct Part: Codable, Sendable {
        public var name: String
        public var owner: String?  // the struct that makes it
        public init(name: String, owner: String?) { (self.name, self.owner) = (name, owner) }
    }
    public var part: String
    public var to: String?  // as typed; without one the answer only says whether it can be renamed
    public var module: String
    public var parts: [Part]  // of the model shown
    public var code: [File]  // every Swift file of the model
    public var config, tests: File?  // code2cad.json and simulation.json
    public var taken: Set<String>  // letCAD's names

    public init(part: String, to: String?, module: String, parts: [Part], code: [File], config: File?, tests: File?, taken: Set<String>) {
        (self.part, self.to, self.module, self.parts, self.code, self.config, self.tests, self.taken) = (part, to, module, parts, code, config, tests, taken)
    }
}

public struct RenameAnswer: Codable, Sendable, Equatable {
    public var problem: String?  // why not
    public var name: String?  // what the part is called now, to start typing from
    public var rename: PartRename?  // none when the name stays as it is
    public init(problem: String? = nil, name: String? = nil, rename: PartRename? = nil) { (self.problem, self.name, self.rename) = (problem, name, rename) }
}

public struct PartRename: Codable, Sendable, Equatable {
    public var edits: [FileEdit]
    public var parts: [String: String]  // each part's name before and after: "cup" and "cup-2" when it's used twice
    public var labels: [String: String]  // the same in the words of the list of parts: "Cup 2"
    public var files: [String: String] = [:]  // the model's files that have another name, without their folder
    public var type: [String]?  // the struct before and after, when it's named by one
    public var notes: [String] = []  // what was left alone and matters
    public init(edits: [FileEdit], parts: [String: String]) {
        (self.edits, self.parts) = (edits, parts)
        labels = Dictionary(parts.map { (partLabel($0.key), partLabel($0.value)) }, uniquingKeysWith: { a, _ in a })
    }
}

// "phone-stand" for PhoneStand: how letCAD names the part a struct makes
public func partName(ofType type: String) -> String {
    let letters = Array(type)
    var name = ""
    for (i, c) in letters.enumerated() {
        let starts = i > 0 && c.isUppercase && (!letters[i - 1].isUppercase || (i + 1 < letters.count && letters[i + 1].isLowercase))
        name += (starts && letters[i - 1] != "_" ? "-" : "") + c.lowercased()
    }
    return name
}

// "Phone stand", as the list of parts has it
public func partLabel(_ name: String) -> String { words(name.replacingOccurrences(of: "-", with: " ")) }
