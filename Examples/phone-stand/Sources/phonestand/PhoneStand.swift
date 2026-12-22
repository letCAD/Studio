import Foundation
import LetCAD

struct PhoneStand: Solid {

    let color = "#4f9d84"
    let depth = 80
    let wall = 4
    let foot = 6
    let lip = 4
    let plug = 14
    let shelf = 22  // how far up the back it is, for the plug to bend under it

    // 50...100
    var width = 70
    // 70...120
    var height = 95
    // 15...35
    var lean = 25
    // 8...16
    var phone = 11

    var angle: Double { lean * .pi / 180 }
    var line: Double { -depth * 0.2 }  // where the back meets the ground
    var front: Plane { Plane(at: [0, line, 1], facing: [0, -cos(angle), sin(angle)]) }

    // round at the top and square at the bottom, which the foot hides
    var back: some Solid {
        Rectangle(width, height).rounded(12)
            .adding { Rectangle(width, 24).at(y: 12 - height / 2) }
            .at(y: height / 2)
            .extruded(h: wall)
            .placed(on: front)
    }

    var body: some Solid {
        let reach = phone + lip

        back
            .extrude(onFace: .facing(front.normal), h: reach) { Rectangle(width, wall).at(y: shelf - height / 2) }
            .extrude(onFace: .facing(front.up).at(.front), h: 5) { Rectangle(width, lip).at(y: (reach - lip) / 2) }
            .cut(onFace: .facing(front.up).at(.bottom), depth: Depth.mm(wall)) { Slot(plug, 6) }
            .adding {
                Rectangle(width + 6, depth).rounded(12).extruded(h: foot, scale: 0.95)
                for x in [-width / 4, width / 4] {
                    Circle(d: 9).at(x: x, y: line + height * sin(angle) * 0.6).extruded(upTo: back)
                }
            }
    }
}
