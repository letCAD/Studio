import Foundation
import OCCTSwift
import LetCAD

// A round case for one Saft LSH20, written with LetCAD. Everything is in mm, Z is up, the battery stands on Z = 0.
struct Model {
    var enclosure = Enclosure()
    var cup = Cup()
    var cap = Cap()
}

extension Model {
    // the same parts, each with the sizes they share
    var fitted: Model {
        var m = self
        m.cup.enclosure = enclosure
        m.cap.enclosure = enclosure
        return m
    }

    // the whole case, put together around the battery standing on z = 0: the printed parts, and the battery as a ghost
    func body(only: Set<String>? = nil) -> some Solid {
        let m = fitted
        return Group {
            if only?.contains("cup") ?? true { m.cup.offset(z: -m.cup.floor).part("cup") }
            if only?.contains("cap") ?? true { m.cap.offset(z: enclosure.splitHeight - m.cap.lipDepth).part("cap") }
            enclosure.battery.ghost("battery")
        }
    }

    // the viewer asks for one part ("cap") to show it alone, or nil for everything
    func build(draft: Bool, only: Set<String>? = nil) throws -> Assembly {
        let built = body(only: only).build()
        var a = Assembly(parts: built.printed, references: built.ghosts)
        a.notes = fitted.cap.notes + built.issues

        if only == nil, let cupShape = built["cup"], let capShape = built["cap"], let battery = built["battery"] {  // checks need every part
            a.clashes = [("cap / cup", capShape, cupShape), ("battery / cup", battery, cupShape), ("battery / cap", battery, capShape)]
            let height = enclosure.innerHeight + cap.top + cup.floor
            a.info = ["Outside ⌀\(mm(2 * enclosure.outerRadius)) x \(mm(height)) mm"]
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
