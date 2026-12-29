import Foundation
import LetCAD

// Joins a round air duct to a rectangular opening. The plate goes against the opening, the duct over the round end.
struct AirDuctAdapter: Solid {

    let color = "#8fa3ad"
    let plate = 4
    let rim = 10     // of the plate, around the funnel
    let corner = 6   // of the funnel, at the plate
    let sections = 9  // outlines in the loft

    var width = 134    // 100...180 Funnel width
    var depth = 80     // 70...120 Funnel depth
    var duct = 95      // 75...125 Round end diameter, outside
    var funnel = 26    // 25...60 Funnel height
    var straight = 20  // 10...40 Round end height
    var wall = 2.5     // 1.6...4

    // The inside is cut out of each piece before they are joined. That is a lot less work for OpenCascade than one cut
    // through them all, where the funnel runs smoothly into the round end
    var body: some Solid {
        Stack(.up) {
            Rectangle(width + 2 * rim, depth + 2 * rim)
                .subtracting { outline(0, inset: wall) }
                .extruded(h: plate)
            shape().subtracting { shape(inset: wall) }
            outline(1).subtracting { outline(1, inset: wall) }
                .extruded(h: straight)
        }
    }

    // The funnel, filled. Once for the outside, and once for the inside.
    func shape(inset: Double = 0) -> Loft {
        Loft((0..<sections).map { i in
            let up = i / (sections - 1)
            return (z: funnel * up, outline: outline(up, inset: inset))
        })
    }

    // The funnel at a height, from 0 at the plate to 1 at the round end: a rectangle with round corners that turns
    // into a circle. It slows down on the way and arrives straight up, so there is no edge where the round end starts.
    func outline(_ up: Double, inset: Double = 0) -> Outline {
        let left = 1 - up
        let done = up + up * up - up * up * up, speed = left * (1 + 3 * up) / funnel

        // where a side leans, a wall is thinner than it is level
        func half(_ size: Double) -> Double {
            let lean = (duct - size) / 2 * speed
            return size / 2 - inset * (1 + lean * lean).squareRoot()
        }
        let x = half(width), y = half(depth), round = corner + inset, r = duct / 2 - inset

        // The eight points where a side and a corner meet, and how far the curve heads on from there. Both shapes have
        // them, so any mix of the two is smooth as well
        func joint(_ i: Int) -> (at: SIMD2<Double>, on: SIMD2<Double>) {
            let angle = .pi / 4 * (Double(i) + 0.5), c = cos(angle), s = sin(angle)
            let right = c > 0 ? 1.0 : -1, back = s > 0 ? 1.0 : -1
            let beside = abs(c) > abs(s)  // on the left or the right side
            let at: SIMD2<Double> = [right * (beside ? x : x - round), back * (beside ? y - round : y)]
            let on: SIMD2<Double> = beside ? [0, right] : [-back, 0]
            let out: SIMD2<Double> = [c, s], ahead: SIMD2<Double> = [-s, c]  // the circle's
            let still: Double = 1 - done  // how much of the rectangle is left
            let bend: Double = 0.552 * round * still, turn: Double = 0.265 * r * done
            let point: SIMD2<Double> = at * still + out * (r * done)
            let heading: SIMD2<Double> = on * bend + ahead * turn
            return (point, heading)
        }
        func piece(_ i: Int) -> Outline.Segment {
            let a = joint(i), b = joint(i + 1)
            return .curve(a.at + a.on, b.at - b.on, to: b.at)
        }
        return Outline(from: joint(0).at, piece(0), piece(1), piece(2), piece(3), piece(4), piece(5), piece(6), piece(7))
    }
}
