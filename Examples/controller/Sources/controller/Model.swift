import Foundation
import OCCTSwift
import LetCADParts
import LetCAD

// A small electronics box bolted to a 2020 rail, made with the LetCADParts library: the holes, posts and hardware
// all follow the screw size chosen, and the screws, inserts and rail are shown as ghosts so the checks can
// see that every screw clears its hole. Everything is in mm, Z is up, the box stands on the rail at z = 0.
struct Model {
    var housing = Housing()
    var lid = Lid()
    var screws = Screws()
}

extension Model {
    var fitted: Model {
        var m = self
        m.housing.screws = screws
        m.lid.housing = m.housing
        return m
    }

    var screwLength: Double { screws.length(lid: lid.thickness) }

    func body(only: Set<String>? = nil) -> some Solid {
        let m = fitted
        let h = m.housing
        let rail = h.outerWidth + 40
        return Group {
            if only?.contains("housing") ?? true { h.part("housing") }
            if only?.contains("lid") ?? true { m.lid.offset(z: h.top).part("lid") }
            // the hardware, where it ends up once screwed together
            ButtonHeadScrew(screws.thread, length: screwLength).at(h.posts).offset(z: h.top + lid.thickness - screws.head.height).ghost("screws")
            screws.insert.at(h.posts).offset(z: h.top).ghost("inserts")
            ButtonHeadScrew(Extrusion.bolt, length: 8).at(h.mountHoles).offset(z: h.wall).ghost("mount screws")
            Extrusion(.p2020, length: rail).rotated(90, around: .y).offset(x: -rail / 2, z: -Extrusion.grid / 2).ghost("rail")
        }
    }

    func build(draft: Bool, only: Set<String>? = nil) throws -> Assembly {
        let built = body(only: only).build()
        var a = Assembly(parts: built.printed, references: built.ghosts, notes: built.issues)
        if only == nil, let housing = built["housing"], let lid = built["lid"], let screws = built["screws"],
           let mount = built["mount screws"], let rail = built["rail"] {  // checks need every part
            a.clashes = [("lid / housing", lid, housing), ("screws / lid", screws, lid), ("screws / housing", screws, housing),
                         ("mount screws / housing", mount, housing), ("mount screws / rail", mount, rail), ("housing / rail", housing, rail)]
        }
        let h = fitted.housing
        a.info = ["Outside \(mm(h.outerWidth)) x \(mm(h.outerDepth)) x \(mm(h.top + lid.thickness)) mm",
                  "Lid: 4 x \(screws.thread) x \(mm(screwLength)) button head (ISO 7380) into \(screws.thread) heat-set inserts",
                  "Rail: 2 x \(Extrusion.bolt) x 8 button head with T-nuts"]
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
