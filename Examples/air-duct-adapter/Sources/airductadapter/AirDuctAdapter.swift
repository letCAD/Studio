import Foundation
import LetCAD

// Joins a round air duct to a rectangular opening. The plate goes against the opening, the duct over the collar.
struct AirDuctAdapter: Solid {

    let color = "#8fa3ad"
    let plate = 4
    let rim = 10  // of the plate, around the funnel

    var width = 134    // 100...200 Funnel width
    var depth = 80     // 70...140 Funnel depth
    var duct = 95      // 60...125 Collar diameter, outside
    var funnel = 26    // 25...60 Funnel height
    var collar = 20    // 10...40 Collar height
    var wall = 2.5     // 1.6...4

    var body: some Solid {
        // The funnel's corners lean in, and a side shorter than the duct leans out. Both make the wall thinner, so its
        // inside starts lower by what leaves them equally thick
        let leanIn = atan((hypot(width, depth) - duct) / 2 / funnel)
        let leanOut = atan(max(0, duct - min(width, depth)) / 2 / funnel)

        Box(width + 2 * rim, depth + 2 * rim, plate)
            .adding { shape() }
            .subtracting { shape(inset: wall, lower: wall * tan((leanIn - leanOut) / 2)) }
    }

    // A rectangle that becomes a circle, once for the outside and once for the inside.
    func shape(inset: Double = 0, lower: Double = 0) -> some Solid {
        let opening = Rectangle(width - 2 * inset, depth - 2 * inset)
        let round = Circle(d: duct - 2 * inset)

        return Stack(.up) {
            opening.extruded(h: plate - lower)
            Loft([(z: 0, profile: opening), (z: funnel, profile: round)])
            round.extruded(h: collar + lower)
        }
    }
}
