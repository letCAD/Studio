import Foundation
import LetCAD

// A plate that stiffens a corner, screwed on from the side
struct Gusset: Solid {

    let color = "#6aa67c"
    let screw = 4.5

    var depth = 80     // 50...140
    var slope = 50     // 35...60 Slope, in degrees
    var edge = 10      // 8...16 Blunt ends
    var thickness = 4  // 2...8

    // no rule says how tall it is: that follows from the slope
    var outline: Outline {
        Outline {
            let base = Line("base"), tip = Line("tip"), brace = Line("brace")
            let top = Line("top"), back = Line("back")

            base.start == .origin
            base.horizontal
            base.length == depth

            tip.perpendicular(to: base)
            tip.length == edge
            brace.heading == 180 - slope
            top.parallel(to: base)
            top.length == tip.length
            back.perpendicular(to: top)
        }
    }

    // the same, worked out by hand for the hole near the top
    var height: Double { edge + (depth - edge) * tan(slope * .pi / 180) }

    var body: some Solid {
        outline
            .subtracting {
                Circle(d: screw).at(x: edge, y: edge)
                Circle(d: screw).at(x: depth - edge, y: edge * 0.8)
                Circle(d: screw).at(x: edge * 0.8, y: height - edge)
            }
            .extruded(h: thickness)
    }
}
