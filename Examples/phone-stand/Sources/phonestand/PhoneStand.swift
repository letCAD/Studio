import Foundation
import Shapes

// A leaning back on a foot, held up by two posts that end where they meet it. The shelf and its lip are drawn on the back's
// own sloped face, so they lean with it.
struct PhoneStand: Solid {
    // code2cad: 50...100 Stand: Width
    var width: Double = 70
    // code2cad: 70...120 Stand: Height of the back
    var height: Double = 95
    // code2cad: 15...35 Stand: Lean, in degrees
    var lean: Double = 25
    // code2cad: 8...16 Phone: Thickness, with its case
    var phone: Double = 11
    // code2cad: 8...20 Phone: Room for the plug
    var plug: Double = 14
    // code2cad: 80...120 Foot: Depth
    var depth: Double = 80
    // code2cad: color
    var color = "#4f9d84"

    let wall = 4.0, foot = 6.0, lip = 4.0
    let shelf = 22.0  // how far up the back it is, for the plug to bend under it

    // the back's face: towards you and up
    var front: SIMD3<Double> { [0, -cos(lean * .pi / 180), sin(lean * .pi / 180)] }
    // where the back meets the ground
    var line: Double { -depth * 0.2 }

    // round at the top and square at the bottom, which the foot hides
    var back: some Solid {
        Rectangle(width, height).rounded(12).adding { Rectangle(width, 24).at(y: 12 - height / 2) }
            .at(y: height / 2)
            .extruded(h: wall)
            .placed(on: Plane(at: [0, line, 1], facing: front))
    }

    var body: some Solid {
        let up = Plane(facing: front).up  // along the back
        let reach = phone + lip

        back
            // drawn from the middle of the face
            .extrude(onFace: .facing(front), h: reach) { Rectangle(width, wall).at(y: shelf - height / 2) }
            // two faces look that way now, the top of the back and the shelf: the shelf is in front
            .extrude(onFace: .facing(up).at(.front), h: 5) { Rectangle(width, lip).at(y: (reach - lip) / 2) }
            .cut(onFace: .facing(up).at(.bottom), depth: Depth.mm(wall)) { Slot(plug, 6) }
            .adding {
                // a foot that narrows a little on its way up
                Rectangle(width + 6, depth).rounded(12).extruded(h: foot, scale: 0.95)
                for x in [-width / 4, width / 4] {
                    Circle(d: 9).at(x: x, y: line + height * sin(lean * .pi / 180) * 0.6).extruded(upTo: back)
                }
            }
    }
}
