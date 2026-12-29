import Foundation

// What the viewer's server asks `c2c copy`, as JSON on its input, and what that answers, as for a RenameRequest
public struct CopyRequest: Codable, Sendable {
    public enum Way: Codable, Sendable, Equatable {
        case look  // only whether it can be repeated, and where its corners would be
        case duplicate(by: Double)  // so far to the right
        case mirror(axis: Axis)
        // sizes as they are written in the code: `40`, or `width - 10`
        case corners(width: String, depth: String)
        case row(count: String, spacing: String, axis: Axis)
        case around(count: String)
    }
    public enum Axis: String, Codable, Sendable { case x, y, z }

    public var way: Way
    public var model: DeleteRequest
    public var package: RenameRequest.File?  // Package.swift, which gets letCAD's Parts for a pattern
    public var hasParts: Bool
    public var taken: Set<String>  // letCAD's names

    public init(_ way: Way, model: DeleteRequest, package: RenameRequest.File?, hasParts: Bool, taken: Set<String>) {
        (self.way, self.model, self.package, self.hasParts, self.taken) = (way, model, package, hasParts, taken)
    }
}

public struct CopyAnswer: Codable, Sendable, Equatable {
    // what is between the four corners when the part is in one of them, as code; none where it's in the middle
    public struct Look: Codable, Sendable, Equatable {
        public var width, depth: String?
        public init(width: String? = nil, depth: String? = nil) { (self.width, self.depth) = (width, depth) }
    }
    public struct Made: Codable, Sendable, Equatable {
        public var edits: [FileEdit]
        public var part: String  // the copy, or the first one of a pattern
        public var place: DeleteAnswer.Place  // its line in the assembly
        public init(edits: [FileEdit], part: String, place: DeleteAnswer.Place) { (self.edits, self.part, self.place) = (edits, part, place) }
    }
    public var problem: String?  // why not
    public var look: Look?
    public var made: Made?
    public init(problem: String? = nil, look: Look? = nil, made: Made? = nil) { (self.problem, self.look, self.made) = (problem, look, made) }
}
