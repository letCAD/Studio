import Foundation

// What the viewer's server asks `c2c delete` and `c2c reference`, as JSON on its input, and what they answer, as for a RenameRequest
public struct DeleteRequest: Codable, Sendable {
    public var part: String
    public var module: String
    public var parts: [RenameRequest.Part]  // of the model shown
    public var printed: [String]  // the names of those that aren't bought
    public var code: [RenameRequest.File]
    public var config, tests: RenameRequest.File?  // code2cad.json and simulation.json

    public init(part: String, module: String, parts: [RenameRequest.Part], printed: [String], code: [RenameRequest.File], config: RenameRequest.File?, tests: RenameRequest.File?) {
        (self.part, self.module, self.parts, self.printed, self.code, self.config, self.tests) = (part, module, parts, printed, code, config, tests)
    }
}

public struct DeleteAnswer: Codable, Sendable, Equatable {
    public struct Place: Codable, Sendable, Equatable {
        public var file: String  // without the folder
        public var line: Int  // from 1
        public init(file: String, line: Int) { (self.file, self.line) = (file, line) }
    }
    public struct Deleted: Codable, Sendable, Equatable {
        public var edits: [FileEdit]
        public var files: [String]  // those that are gone, without the folder
        public var type: String  // the struct that made it
        public var shows: String  // the file of the assembly, without the folder
        public var parts: [String]  // all that went: a pattern makes several in one line
        public init(edits: [FileEdit], files: [String], type: String, shows: String, parts: [String]) { (self.edits, self.files, self.type, self.shows, self.parts) = (edits, files, type, shows, parts) }
    }
    public var problem: String?  // why not
    public var place: Place?  // and the code that is in the way
    public var deleted: Deleted?
    public init(problem: String? = nil, place: Place? = nil, deleted: Deleted? = nil) { (self.problem, self.place, self.deleted) = (problem, place, deleted) }
}

// a part that is made becomes one that is only shown, or the other way round
public struct ReferenceAnswer: Codable, Sendable, Equatable {
    public struct Changed: Codable, Sendable, Equatable {
        public var edits: [FileEdit]
        public var isReference: Bool  // what it is now
        public var place: DeleteAnswer.Place  // its first line in an assembly
        public var notes: [String]  // what was left alone and matters
        public init(edits: [FileEdit], isReference: Bool, place: DeleteAnswer.Place, notes: [String]) { (self.edits, self.isReference, self.place, self.notes) = (edits, isReference, place, notes) }
    }
    public var problem: String?  // why not
    public var changed: Changed?
    public init(problem: String? = nil, changed: Changed? = nil) { (self.problem, self.changed) = (problem, changed) }
}
