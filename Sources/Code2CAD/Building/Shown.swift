import Code2CADCore
import Foundation

// a build that is shown
struct Shown {
    let folder: URL
    let date: Date
    var isExport = false  // made by `letcad build`, in the project's own `out`
}

extension Report {
    static func read(in folder: URL) -> Report? {
        try? JSONDecoder().decode(Report.self, from: Data(contentsOf: folder.appendingPathComponent("report.json")))
    }

    // the parts and those that are only shown
    var all: [Part] { parts + references }

    // The live program's code is longer on the lines with numbers, and may be spaced otherwise, so where it says a part's
    // colour and material are written isn't where they are in the files
    static func placeCalls(in folder: URL, from made: LiveCode, to now: LiveCode) {
        guard var report = read(in: folder) else { return }
        func place(_ file: String?, _ line: Int?, _ column: Int?) -> (line: Int, column: Int)? {
            guard let file, let line, let column else { return nil }
            return made.place(file, line: line, column: column, in: now)
        }
        func placed(_ part: Part) -> Part {
            var part = part
            if let at = place(part.paint?.file, part.paint?.line, part.paint?.column) {
                part.paint?.line = at.line
                part.paint?.column = at.column
            }
            if let at = place(part.material?.file, part.material?.line, part.material?.column) {
                part.material?.line = at.line
                part.material?.column = at.column
            }
            return part
        }
        report.parts = report.parts.map(placed)
        report.references = report.references.map(placed)
        try? report.write(to: folder)
    }
}
