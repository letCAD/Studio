import Code2CADCore
import Foundation

// the default sizes in the source files, so a new default can be used before it is compiled
struct SizeCode: Equatable {
    var defaults: [String: Double] = [:]
    private var rest: [String: String] = [:]  // the code without those numbers

    init(_ files: [String: String]) {
        rest = files
        for mark in scanSizes(files).marks {
            var lines = rest[mark.file]!.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            lines[mark.line] = lines[mark.line].replacing(/= *-?[0-9]+(?:\.[0-9]+)?/, with: "= #", maxReplacements: 1)
            rest[mark.file] = lines.joined(separator: "\n")
            defaults[mark.key] = mark.value
        }
    }

    func differsOnlyInSizes(from other: SizeCode) -> Bool { rest == other.rest && defaults.keys == other.defaults.keys }

    // sizes with another default than in the other code
    func changes(from other: SizeCode) -> [String: Double] { defaults.filter { other.defaults[$0.key] != $0.value } }
}
