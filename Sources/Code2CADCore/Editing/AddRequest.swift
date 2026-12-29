import Foundation

// What the viewer's server asks `c2c add`, as JSON on its input, and what that answers, as for a RenameRequest
public struct AddRequest: Codable, Sendable {
    public enum Shape: String, Codable, Sendable, CaseIterable { case cube, cylinder }
    public var shape: Shape?  // without one the answer only says whether a part can be added, and the names it could have
    public var name: String?  // as typed
    public var right: Double  // where the model ends along x; the part goes beside it
    public var module: String
    public var parts: [String]  // the names of those of the model shown
    public var code: [RenameRequest.File]
    public var config: RenameRequest.File?
    public var taken: Set<String>  // letCAD's names

    public init(shape: Shape?, name: String?, right: Double, module: String, parts: [String], code: [RenameRequest.File], config: RenameRequest.File?, taken: Set<String>) {
        (self.shape, self.name, self.right, self.module, self.parts, self.code, self.config, self.taken) = (shape, name, right, module, parts, code, config, taken)
    }
}

public struct AddAnswer: Codable, Sendable {
    public var problem: String?  // why not
    public var names: [String: String]?  // a free one for each shape, to start typing from
    public var added: Added?
    public struct Added: Codable, Sendable {
        public var edits: [FileEdit]
        public var part: String  // its name in the model
        public var file: String  // its new file, without the folder
        public init(edits: [FileEdit], part: String, file: String) { (self.edits, self.part, self.file) = (edits, part, file) }
    }
    public init(problem: String? = nil, names: [String: String]? = nil, added: Added? = nil) { (self.problem, self.names, self.added) = (problem, names, added) }
}
