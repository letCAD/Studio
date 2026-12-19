import Foundation
import OCCTSwift
import Shapes

// A round case for one Saft LSH20, written with Shapes. Everything is in mm, Z is up, the battery stands on Z = 0.
struct Model {
    var enclosure = Enclosure()
    var cup = Cup()
    var cap = Cap()
}

extension Model {
    // the whole case: the parts that are printed, and the battery as a ghost
    @SolidBuilder func body(only: Set<String>? = nil) -> some Solid {
        if only?.contains("cup") ?? true { cup.body(enclosure).part("cup") }
        if only?.contains("cap") ?? true { cap.body(enclosure).part("cap") }
        enclosure.battery.ghost("battery")
    }

    // the viewer asks for one part ("cap") to show it alone, or nil for everything
    func build(draft: Bool, only: Set<String>? = nil) throws -> Assembly {
        let built = body(only: only).build()
        var a = Assembly(parts: built.printed, references: built.ghosts)
        a.notes = cap.notes(enclosure) + built.issues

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
