import Foundation
import Parts

// What the gears share, and the rest of the gearbox follows.
struct GearSet {

    let ratio: Int
    let module, width, play: Double
    let gap = 0.5  // between the gears and the carrier

    // Three planets fit evenly when the sun's and the ring's teeth add up to a multiple of 3
    let ring: Int = 72
    var sun: Int { ring / (ratio - 1) }
    var planet: Int { (ring - sun) / 2 }

    let places: [Double] = [0, 120, 240]                     // of the planets, in degrees
    var axis: Double { module * (sun + planet) / 2 }         // from the middle to a planet's
    var axles: [SIMD2<Double>] { Pattern.circle(3, d: 2 * axis) }

    // The largest bearing that leaves enough of the planet around it. The screw through it is the planet's axle
    var bearing: Bearing.Size {
        let most = module * (planet - 2.5) - 2 * 2.2
        return [.b625, .b624].first { $0.dimensions.outer <= most } ?? .b623
    }
    var bearingAt: Double { (width - bearing.dimensions.width) / 2 }  // halfway up the planet
    var axle: Metric { Metric(bearing.dimensions.bore) }

    // A planet's own turn at a place around the sun, so its teeth stand in the ring's gaps there
    func planetAngle(_ place: Double) -> Double { -place * ring / planet }
    // and the sun's, so its teeth stand in the planets' gaps
    func sunAngle(_ turn: Double) -> Double { turn + 180.0 * (planet - 1) / sun }
}

// The outline of a gear, or with `inside` of the hole in a ring that such a gear turns in.
struct Teeth {

    let count: Int
    let module, play: Double
    let inside: Bool

    let pressure = Double.pi / 9  // 20°, as nearly all gears

    var outline: some Profile {
        let pitch = module * count / 2
        let low = pitch - (inside ? 1 : 1.25) * module, high = pitch + (inside ? 1.25 : 1) * module
        let tooth = tooth(from: low - module, to: high)
        return Circle(r: low).adding { for i in 0..<count { tooth.rotated(i * 360.0 / count) } }
    }

    // Each side is an involute, the path of the end of a string unwound from the base circle. It keeps the speed even.
    func tooth(from low: Double, to high: Double) -> Outline {
        let pitch = module * count / 2, base = pitch * cos(pressure)
        let end = ((high / base) * (high / base) - 1).squareRoot()  // how far the string is unwound at the tip, in radians
        let half = .pi / (2 * count) + (inside ? play : -play) / (2 * pitch) + tan(pressure) - pressure  // half its angle at the base

        // on the lower side, and mirrored
        func at(_ r: Double, _ angle: Double) -> SIMD2<Double> { [r * cos(angle), r * sin(angle)] }
        func mirrored(_ p: SIMD2<Double>) -> SIMD2<Double> { [p.x, -p.y] }

        let start = at(base, -half)
        let corner = at(high, end - atan(end) - half)
        let arriving = corner - at(base * end * end / 3, end - half)
        return Outline(
            from: at(min(low, base - module), -half),
            .line(to: start),
            .curve(start, arriving, to: corner),
            .arc(through: [high, 0], to: mirrored(corner)),
            .curve(mirrored(arriving), mirrored(start), to: mirrored(start)),
            .line(to: at(min(low, base - module), half)))
    }
}

// The gear in the middle, with the input shaft. Its boss stands on the bearing in the base.
struct Sun: Solid {

    let color = "#e0a030"
    let sticksOut = 14

    let gears: GearSet
    let boss: Double  // down to the bearing
    let bearing: Bearing.Size

    var body: some Solid {
        let shaft = bearing.dimensions.bore, down = boss + 8 + sticksOut

        Teeth(count: gears.sun, module: gears.module, play: gears.play, inside: false).outline
            .extruded(h: gears.width)
            .adding {
                Cylinder(d: shaft + 2, h: boss).offset(z: -boss)
                Cylinder(d: shaft, h: down)
                    .subtracting { Box(shaft, shaft, sticksOut - 2).offset(x: 0.9 * shaft, z: -1) }  // a flat, for a coupling
                    .offset(z: -down)
            }
    }
}

struct Planet: Solid {

    let color = "#4f8fc0"
    let shoulder = 1  // the bearing presses in from the top, against this

    let gears: GearSet

    var body: some Solid {
        let outer = gears.bearing.dimensions.outer, bottom = gears.bearingAt

        Teeth(count: gears.planet, module: gears.module, play: gears.play, inside: false).outline
            .extruded(h: gears.width)
            .subtracting {
                Cylinder(d: outer - 2 * shoulder, h: gears.width + 2).offset(z: -1)
                Cylinder(d: outer + 0.1, h: gears.width).offset(z: bottom)
            }
    }
}
