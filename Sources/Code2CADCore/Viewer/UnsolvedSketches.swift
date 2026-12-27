import Foundation

// The sketches drawn by rules that can't be made, from the instant preview's JSON, which has every sketch and whether it
// was solved. A build says so in its notes, beside what is only good to know, and then goes on without the part.
public struct UnsolvedSketches: Decodable, Sendable {
    private struct Sketch: Decodable, Sendable {
        let solved: Bool
        let notes: [String]
    }
    private let sketches: [Sketch]?

    public init(preview: String?) {
        self = preview.flatMap { try? JSONDecoder().decode(Self.self, from: Data($0.utf8)) } ?? Self(sketches: nil)
    }

    private init(sketches: [Sketch]?) { self.sketches = sketches }

    // a build's notes, without the ones that say why a sketch can't be made: those are problems. The last note of a sketch
    // is what stopped it, and a loft writes the notes of its sketch as one
    public func sort(_ notes: [String]) -> (problems: [String], notes: [String]) {
        let reasons = (sketches ?? []).filter { !$0.solved }.compactMap(\.notes.last)
        let stops = { (note: String) in note.hasPrefix("Outline: ") && reasons.contains { note.hasSuffix($0) } }
        return (notes.filter(stops), notes.filter { !stops($0) })
    }
}
