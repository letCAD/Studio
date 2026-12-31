import StudioCore
import Foundation

// the default sizes in the source files, so a new default can be used before it is compiled
// and the colours, which are only read from the text
struct SizeCode: Equatable {
    var defaults: [String: Double] = [:]
    var colors: [ColorMark] = []
    var checksRequirements = false  // a `code2cad: requirement wall(…)` or `gap(…)` to check after each exact build
    private var rest: [String: String] = [:]  // the code without those numbers and colours

    init(_ files: [String: String]) {
        rest = files
        let scan = scanSizes(files)
        colors = scan.colors
        checksRequirements = scan.requirements.contains { $0.check != nil }
        for mark in scan.colors {
            var lines = rest[mark.file]!.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            lines[mark.line] = lines[mark.line].replacing(/"#[0-9A-Fa-f]{6}"/, with: "\"#\"", maxReplacements: 1)
            rest[mark.file] = lines.joined(separator: "\n")
        }
        for mark in scan.marks {
            var lines = rest[mark.file]!.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            if let names = mark.names {
                let line = lines[mark.line] as NSString, name = names[Int(mark.value)]
                lines[mark.line] = line.replacingCharacters(in: NSRange(location: mark.column, length: name.utf16.count), with: "?")
                rest[mark.file] = lines.joined(separator: "\n")
                defaults[mark.key] = mark.value
                continue
            }
            let value = mark.isBool ? /= *(?:true|false)/ : /= *-?[0-9]+(?:\.[0-9]+)?/
            lines[mark.line] = lines[mark.line].replacing(value, with: mark.isBool ? "= ?" : "= #", maxReplacements: 1)
            rest[mark.file] = lines.joined(separator: "\n")
            defaults[mark.key] = mark.value
        }
    }

    func differsOnlyInSizes(from other: SizeCode) -> Bool { rest == other.rest && defaults.keys == other.defaults.keys }

    // the page repaints, nothing is compiled or built
    func differsOnlyInColors(from other: SizeCode) -> Bool { rest == other.rest && defaults == other.defaults }

    // sizes with another default than in the other code
    func changes(from other: SizeCode) -> [String: Double] { defaults.filter { other.defaults[$0.key] != $0.value } }
}
