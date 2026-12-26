import Foundation
import LetCAD

// Two gears run together when they have the same module, their helix angles are opposite, and their shafts are
// module * (teeth + teeth) / 2 apart.
struct Gear: Solid {

    let color = "#d9a441"
    let pressure = Double.pi / 9  // 20°, as nearly all gears
    let hub = 4                   // around the bore

    var teeth: Int = 28  // 17...60
    var module = 2       // 1, 1.5, 2, 2.5, 3
    var width = 12       // 5...30
    var helix = 20       // -30...30
    var bore = 8         // 3...12
    var play = 0.1       // 0...0.3

    var pitch: Double { module * teeth }  // the diameter where two gears meet
    var root: Double { pitch - 2.5 * module }

    var body: some Solid {
        let turn = width * tan(helix * .pi / 180) / (pitch / 2) * 180 / .pi
        let inside = bore + 2 * hub, outside = root - 4 * module

        Circle(d: root)
            .adding { for i in 0..<teeth { tooth.rotated(i * 360.0 / teeth) } }
            .extruded(h: width, twist: turn)
            .subtracting {
                Cylinder(d: bore, h: width + 2).offset(z: -1)
                if outside > inside + 4 {  // a thinner middle, when there is room for one
                    let recess = Circle(d: outside).subtracting { Circle(d: inside) }.extruded(h: width / 4 + 1)
                    recess.offset(z: -1)
                    recess.offset(z: width * 3 / 4)
                }
            }
    }

    // Each side is an involute, the path of the end of a string unwound from the base circle. It keeps the speed even.
    var tooth: Outline {
        let base = pitch / 2 * cos(pressure), tip = pitch / 2 + module
        let end = ((tip / base) * (tip / base) - 1).squareRoot()  // how far the string is unwound at the tip, in radians
        let half = .pi / (2 * teeth) - play / (2 * pitch / 2) + tan(pressure) - pressure  // the tooth's half angle at the base

        // on the lower side, and mirrored
        func at(_ r: Double, _ angle: Double) -> SIMD2<Double> { [r * cos(angle), r * sin(angle)] }
        func mirrored(_ p: SIMD2<Double>) -> SIMD2<Double> { [p.x, -p.y] }

        let start = at(base, -half)
        let corner = at(tip, end - atan(end) - half)
        let arriving = corner - at(base * end * end / 3, end - half)
        return Outline(
            from: at(root / 2 - module, -half),
            .line(to: start),
            .curve(start, arriving, to: corner),
            .arc(through: [tip, 0], to: mirrored(corner)),
            .curve(mirrored(arriving), mirrored(start), to: mirrored(start)),
            .line(to: at(root / 2 - module, half)))
    }
}
