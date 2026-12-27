import Foundation
import LetCAD

// A surfboard fin for Futures boxes: a blade lofted through foils, on a tab that slides into the box.
// Inside curve is the share of the thickness on the inside: 0 is flat, 50 the same as outside, for a centre fin.
// The taller tab is for side fins, the shorter for centre and rear quad ones.
// The front is at x = 0 and the board's surface at z = 0. Try a printed tab in your box first: boxes and printers differ.
struct SurfFin: Solid {

    let color = "#1f9e8f"
    let sections = 14       // foils in the loft
    let edge = 0.8          // the trailing edge, thick enough to print
    let curl = 8            // how far the back turns in at the tip, so it isn't a spike
    let fullest = 0.35      // where the foil is thickest, from its front

    var height = 115        // 70...150
    var base = 111          // 95...125
    var sweep = 32          // 10...45
    var thickness = 7       // 5...9
    var inside = 0          // 0...50 Inside curve, %
    var cant = 6            // 0...10
    var left = false

    var tabHeight = 17.7    // 12.7, 17.7
    var tabWidth = 6.35     // 6...7.2

    var body: some Solid {
        let fin = Group {
            Loft((0..<sections).map { i in
                // closer together near the tip, where the outline turns fastest
                let up = 0.998 * sin(.pi / 2 * i / (sections - 1))
                return (z: height * up, outline: foil(up))
            })
            tab
        }
        if left { fin.mirrored(.y) } else { fin }
    }

    // The foil at a height, from 0 at the board to 1 at the tip.
    func foil(_ up: Double) -> Outline {
        let tip = base / 2 + height * tan(sweep * .pi / 180)
        let round = 1 - (1 - up * up).squareRoot()
        let front = tip * (0.45 * up + 0.55 * round)
        let back = base + (tip + curl - base) * pow(up, 3) - 0.12 * base * up * (1 - up) - curl * (1 - (1 - pow(up, 12)).squareRoot())
        let chord = back - front

        let thick = thickness * (chord / base).squareRoot()
        let flat = -thickness / 2 + thickness * inside / 100 + height * up * tan(cant * .pi / 180)  // the line the foil is drawn on
        let share = inside / 100, blunt = min(edge, thick / 2)
        let outer = thick * (1 - share), inner = -thick * share
        let upper = blunt * (1 - share), lower = -blunt * share  // the two sides of the trailing edge

        func p(_ along: Double, _ y: Double) -> SIMD2<Double> { [front + chord * along, flat + y] }

        return Outline(
            from: p(0, 0),
            .curve(p(0, inner * 0.6), p(fullest * 0.4, inner), to: p(fullest, inner)),
            .curve(p(0.6, inner), p(0.8, min(lower, inner * 0.55)), to: p(1, lower)),
            .line(to: p(1, upper)),
            .curve(p(0.8, max(upper, outer * 0.55)), p(0.6, outer), to: p(fullest, outer)),
            .curve(p(fullest * 0.4, outer), p(0, outer * 0.6), to: p(0, 0)))
    }

    // The box holds the tab by a pin in the slot at the back and a screw in the notch at the front.
    var tab: some Solid {
        let length = 113, slot = 4.4
        let deep = tabHeight > 15
        let notch: [SIMD2<Double>] = deep
            ? [[0, -5.5], [3.8, -10], [1.05, -12.32], [2.1, -17.7]]
            : [[0, -4.5], [2, -6.7], [0.03, -9.25], [0.7, -12.7]]

        return Outline([[0, 0]] + notch + [[length, -tabHeight], [length, 0]])
            .subtracting { Slot(2 * (3.3 + slot / 2), slot).at(x: length, y: -6.4) }
            .extruded(h: tabWidth, both: true)
            .placed(on: Plane(facing: .front))
    }
}
