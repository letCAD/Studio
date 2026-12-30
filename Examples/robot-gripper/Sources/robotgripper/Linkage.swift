import Foundation
import Parts

// Where the pivots are, and the rest of the gripper follows. The fingers point to the front. All of it is for the right side; the left is its mirror image.
//
//     gear ───── side        both stand on the base
//       \         \
//     gear arm   side arm
//         \         \
//        finger ── finger
struct Linkage {

    static let bearing = Bearing.Size.b623  // in each pivot but the servo's

    // An MG90S or one of its many copies: measure yours. The top of its tabs is at z = 0, against the base
    let servo = Servo(.mg90s)
    var hornAt: Double { servo.bodyTop - servo.tabThickness + 0.3 }

    let reach, opening: Double

    let closed = 5     // the arms' angle from straight ahead when the pads touch, in degrees
    let thickness = 7  // of the arms
    let shoulder = 2   // the bearings press in from the top, against this. A screw head hides below it
    let gap = 0.5      // between the arms and what is above and below them

    let teeth: Int = 24
    let module = 1.25

    // the arms' angle that puts the pads this far apart
    var angle: Double { asin(sin(closed * .pi / 180) + opening / 2 / reach) * 180 / .pi }

    // from an arm's pivot on the base to its other end
    var swing: SIMD2<Double> { swing(at: angle) }
    func swing(at degrees: Double) -> SIMD2<Double> { [reach * sin(degrees * .pi / 180), -reach * cos(degrees * .pi / 180)] }

    // The pivots on the base. The line between them crosses the arms at about a right angle halfway, so they never fold flat
    let between: SIMD2<Double> = [21, 12]
    var gear: SIMD2<Double> { [module * teeth / 2, 0] }  // the two gears meet in the middle
    var side: SIMD2<Double> { gear + between }

    var eye: Double { Self.bearing.dimensions.outer + 2 * 2.2 }  // around a bearing
    var bearingTop: Double { thickness - shoulder - Self.bearing.dimensions.width }  // from it to the arm's top

    // on both sides. The servo holds the left gear
    var fixedPivots: [SIMD2<Double>] { [gear, side, left(side)] }
    var fingerPivots: [SIMD2<Double>] { [gear + swing, side + swing, left(gear + swing), left(side + swing)] }
    var bearings: [SIMD2<Double>] { fixedPivots + fingerPivots }
    var columns: [SIMD2<Double>] { [[-12, 26], [12, 26]] }  // hold the cover at the back

    func left(_ p: SIMD2<Double>) -> SIMD2<Double> { [-p.x, p.y] }

    // the hole a bearing presses into, from the bottom of an arm up
    var seat: some Solid {
        let outer = Self.bearing.dimensions.outer
        return Group {
            Cylinder(d: outer - 2, h: thickness + 2).offset(z: -1)
            Cylinder(d: outer + 0.1, h: thickness).offset(z: shoulder)
        }
    }
}
