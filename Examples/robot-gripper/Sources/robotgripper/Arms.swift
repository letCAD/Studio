import Foundation
import Parts

// Turns with the other gear arm. The left one sits on the servo's horn, the right one on a bearing.
// Its pivot on the base is at the origin and it points to the front.
struct GearArm: Solid {

    let color = "#e0a030"

    let links: Linkage
    let play: Double
    let horn: Servo.Horn?

    // On one arm a tooth points straight at the other arm, and on the other a gap does. Teeth only where they ever meet
    var outline: some Profile {
        let step = 360.0 / links.teeth
        let first = 180 + (horn == nil ? step / 2 : 0)
        let teeth = Teeth(count: links.teeth, module: links.module, play: play)

        return Circle(r: teeth.root)
            .adding {
                for i in -6...2 { teeth.tooth.rotated(first + i * step) }
                Slot(links.reach + links.eye, links.eye).rotated(90).at(y: -links.reach / 2)
            }
    }

    var body: some Solid {
        outline.extruded(h: links.thickness)
            .subtracting {
                links.seat.offset(y: -links.reach)
                if let horn {
                    horn.outline.offset(by: 0.15).extruded(h: horn.height).offset(z: Servo().hornAt - Base.armsAt)
                    Cylinder(d: 7.5, h: 2).offset(z: -1)
                    Cylinder(d: 5, h: links.thickness + 2).offset(z: -1)  // for the screw that holds the horn
                } else {
                    links.seat
                }
            }
    }
}

// Keeps the finger parallel.
struct SideArm: Solid {

    let color = "#5b8ec4"

    let links: Linkage

    var body: some Solid {
        Slot(links.reach + links.eye, links.eye).rotated(90).at(y: -links.reach / 2)
            .extruded(h: links.thickness)
            .subtracting {
                links.seat
                links.seat.offset(y: -links.reach)
            }
    }
}

// Gear teeth. Each side is an involute, the path of the end of a string unwound from the base circle. It keeps the speed even.
struct Teeth {

    let count: Int
    let module, play: Double

    let pressure = Double.pi / 9  // 20°, as nearly all gears

    var pitch: Double { module * count / 2 }  // the radius where two gears meet
    var root: Double { pitch - 1.25 * module }

    // the one that points along X
    var tooth: Outline {
        let base = pitch * cos(pressure), high = pitch + module, low = min(root, base) - module
        let end = ((high / base) * (high / base) - 1).squareRoot()  // how far the string is unwound at the tip, in radians
        let half = .pi / (2 * count) - play / (2 * pitch) + tan(pressure) - pressure  // half its angle at the base

        // on the lower side, and mirrored
        func at(_ r: Double, _ angle: Double) -> SIMD2<Double> { [r * cos(angle), r * sin(angle)] }
        func mirrored(_ p: SIMD2<Double>) -> SIMD2<Double> { [p.x, -p.y] }

        let start = at(base, -half)
        let corner = at(high, end - atan(end) - half)
        let arriving = corner - at(base * end * end / 3, end - half)
        return Outline(
            from: at(low, -half),
            .line(to: start),
            .curve(start, arriving, to: corner),
            .arc(through: [high, 0], to: mirrored(corner)),
            .curve(mirrored(arriving), mirrored(start), to: mirrored(start)),
            .line(to: at(low, half)))
    }
}
