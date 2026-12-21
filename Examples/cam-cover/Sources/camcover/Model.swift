import Foundation
import OCCTSwift
import LetCAD

// One cover on a piece of panel with its cam lock, to try the fit. All sizes in mm.
struct Model {
    var cover = CamCover()
    var panel = Panel()
}

extension Model {
    // the panel has the cover's hole and cam
    var fitted: Model {
        var m = self
        m.panel.hole = cover.hole
        m.panel.depth = cover.depth
        return m
    }

    var body: some Solid {
        let m = fitted
        return Group {
            m.cover.part("cover")
            m.panel.offset(z: -m.panel.thickness).ghost("panel")  // its face at z = 0, where the head sits
        }
    }

    func build(draft: Bool) throws -> Assembly {
        let built = body.build()
        var a = Assembly(parts: built.printed, references: built.ghosts, notes: built.issues)
        if cover.diameter < cover.hole + 2 { a.notes.append("The head barely covers the hole") }
        if cover.barb > cover.wall * 0.5 { a.notes.append("A barb this big for the wall may not squeeze in") }
        a.info = ["Head ⌀\(mm(cover.diameter)) x \(mm(cover.height)) mm, barb reaches ⌀\(mm(2 * (cover.skirt + cover.barb))) mm"]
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
