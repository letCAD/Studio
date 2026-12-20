import Foundation
import OCCTSwift
import Shapes

// A screw-top bottle and its cap, written with Shapes to show most of what it does: a revolved half section,
// rounding and hollowing, threads, knurling with a `for`, chamfers on the edges a cut made, engraved text,
// a swept loop, and measuring. Everything is in mm, Z is up, the bottle stands on z = 0.
struct Model {
    var bottle = Bottle()
    var cap = Cap()
}

extension Model {
    // the same parts, each with what it shares: the cap gets the bottle's neck. A draft leaves out the threads,
    // the slowest step, so sliding stays quick
    func fitted(draft: Bool = false) -> Model {
        var m = self
        m.bottle.smooth = draft
        m.cap.bottle = m.bottle
        m.cap.smooth = draft
        return m
    }

    func body(only: Set<String>? = nil, draft: Bool = false) -> some Solid {
        let m = fitted(draft: draft)
        return Group {
            if only?.contains("bottle") ?? true { m.bottle.part("bottle") }
            if only?.contains("cap") ?? true { m.cap.part("cap") }
        }
    }

    func build(draft: Bool, only: Set<String>? = nil) throws -> Assembly {
        let built = body(only: only, draft: draft).build()
        var a = Assembly(parts: built.printed, references: built.ghosts, notes: built.issues)

        if bottle.neckRadius + bottle.threadDepth + 1 > bottle.diameter / 2 { a.notes.append("The neck is as wide as the bottle") }
        if let holds = bottle.outside.volume, let plastic = built.volume(of: "bottle") {
            a.info.append("Holds about \(Int((holds - plastic) / 1000)) ml")
        }
        if let size = built.size(of: "cap") { a.info.append("Cap ⌀\(mm(size.x)) x \(mm(size.z)) mm") }
        if only == nil, let b = built["bottle"], let c = built["cap"] {
            // the threads mesh, so they may touch but not overlap
            a.clashes = [("cap / bottle", c, b)]
        }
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

func mm(_ v: Double) -> String { String(format: "%.1f", v) }
