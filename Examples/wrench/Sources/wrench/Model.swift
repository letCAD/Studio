import Foundation
import OCCTSwift
import LetCAD

// One part, nothing else. All sizes in mm.
struct Model {
    var wrench = Wrench()
}

extension Model {
    var body: some Solid {
        wrench.part("wrench")
    }

    func build(draft: Bool) throws -> Assembly {
        let built = body.build()
        var a = Assembly(parts: built.printed, notes: built.issues)
        if let volume = built.volume(of: "wrench") { a.info = ["\(String(format: "%.1f", volume / 1000)) cm³"] }
        return a
    }
}

struct Assembly {
    var parts: [(name: String, shape: Shape)] = []
    var references: [(name: String, shape: Shape)] = []
    var clashes: [(name: String, a: Shape, b: Shape)] = []
    var notes: [String] = []
    var info: [String] = []
}
