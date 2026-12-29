import Foundation

// A call added right after one of the steps of a part's body, while the part is shown as it was after that step, see StepBack.
// EdgeEdit and HoleEdit say what the call is; without a step they put it at the end
public enum StepEdit {
    public struct Place: Codable, Sendable, Equatable {
        public let step: Int  // in the body, from 0
        public let name: String  // the one the page shows there, as the code may have changed since

        public init(step: Int, name: String) { (self.step, self.name) = (step, name) }
    }

    // the steps up to there, which have to be one solid with its modifiers
    static func steps(_ owner: String, to place: Place, in files: [(path: String, text: String)]) throws -> (body: StepBack.Body, done: ArraySlice<CodeSteps.Step>) {
        guard let body = StepBack.body(of: owner, in: Dictionary(files.map { ($0.path, $0.text) }) { a, _ in a }), body.steps.indices.contains(place.step),
              body.steps[place.step].name == place.name else { throw ConfigError("The code of \(owner) changed in the meantime, click the step again") }
        let done = body.steps[...place.step]
        guard done.first?.kind == "shape", done.dropFirst().allSatisfy({ !$0.starts }) else { throw ConfigError("At this step \(owner) isn't one solid with its modifiers, change it in the code") }
        return (body, done)
    }

    static func add(_ call: String, to owner: String, after place: Place, in files: [(path: String, text: String)]) throws -> (file: String, change: FileEdit.Change) {
        let (body, done) = try steps(owner, to: place, in: files), text = files.first { $0.path == body.file }!.text
        let units = Units(EdgeEdit.masked(text)), end = done.last!.to + (done.last!.off ? StepOff.closing.utf16.count : 0)
        func blank(_ i: Int) -> Bool { units.is(i, " ") || units.is(i, "\t") || units.is(i, "\r") }
        func lineStart(_ i: Int) -> Int { var i = i; while i > 0, !units.is(i - 1, "\n") { i -= 1 }; return i }
        func indent(_ i: Int) -> String { text.slice(utf16: lineStart(i), i).prefix { $0 == " " || $0 == "\t" }.description }
        func startsLine(_ i: Int) -> Bool { (lineStart(i)..<i).allSatisfy(blank) }

        var at = end, new = call
        while at < units.count, blank(at) { at += 1 }
        if units.is(at, "\n") {
            // over the end of the line, so a comment there stays with its step
            if units.is(at - 1, "\r") { at -= 1 }
            let chain = body.steps.prefix { $0.from == done[0].from || !$0.starts }
            let before = chain.dropFirst().first { startsLine($0.from) }.map { indent($0.from) }
                ?? (lineStart(end) == lineStart(done[0].from) ? indent(end) + "    " : indent(end))  // level with a `}`
            new = (text.contains("\r\n") ? "\r\n" : "\n") + before + call
        } else {
            at = end
        }
        return (body.file, .init(at: text.slice(utf16: 0, at).utf8.count, old: "", new: new))
    }

    static func isHollow(_ step: CodeSteps.Step) -> Bool { step.kind == "hollow" && !step.off }
}
