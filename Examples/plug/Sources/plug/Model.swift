import Foundation
import OCCTSwift
import LetCAD

// One plug, with a piece of panel around it to try the fit. All sizes in mm.
struct Model {
    var plug = Plug()
    var panel = Panel()
}

extension Model {
    // the panel has the plug's hole
    var fitted: Model {
        var m = self
        m.panel.hole = plug.hole
        m.panel.depth = plug.depth
        return m
    }

    var body: some Solid {
        let m = fitted
        return Group {
            m.plug.part("plug")
            m.panel.offset(z: -m.panel.thickness).ghost("panel")  // its face at z = 0, where the head sits
        }
    }

    func build(draft: Bool) throws -> Assembly {
        let built = body.build()
        var a = Assembly(parts: built.printed, references: built.ghosts, notes: built.issues)
        if plug.length > plug.depth { a.notes.append("The stem is \(mm(plug.length - plug.depth)) mm longer than the hole is deep") }
        if plug.headDiameter < plug.hole + 2 { a.notes.append("The head barely covers the hole") }
        a.info = ["Head ⌀\(mm(plug.headDiameter)) x \(mm(plug.headHeight)) mm, ribs reach ⌀\(mm(plug.hole + 2 * plug.grip)) mm"]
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
