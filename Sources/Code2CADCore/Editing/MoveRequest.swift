import Foundation

// What the viewer's server asks `c2c move`, as JSON on its input, and what that answers, as for a RenameRequest
public struct MoveRequest: Codable, Sendable {
    public var model: DeleteRequest  // the part, and the code it is in
    public var by: [Double]?  // x, y and z in mm; without them the answer only says how it can be moved
    public init(_ model: DeleteRequest, by: [Double]?) { (self.model, self.by) = (model, by) }
}

public struct MoveAnswer: Codable, Sendable, Equatable {
    public struct Look: Codable, Sendable, Equatable {
        public var at: [Double]  // the number a move changes, on each axis: 20 for `.offset(x: 20)`, 5 for `x: wall + 5`, 0 for `x: wall`
        public var with: [String]  // the parts inside it, which move along
        public init(at: [Double], with: [String]) { (self.at, self.with) = (at, with) }
    }
    public struct Moved: Codable, Sendable, Equatable {
        public var edits: [FileEdit]
        public var place: DeleteAnswer.Place  // where its place is written now
        public init(edits: [FileEdit], place: DeleteAnswer.Place) { (self.edits, self.place) = (edits, place) }
    }
    public var problem: String?  // why not
    public var look: Look?
    public var moved: Moved?
    public init(problem: String? = nil, look: Look? = nil, moved: Moved? = nil) { (self.problem, self.look, self.moved) = (problem, look, moved) }
}
