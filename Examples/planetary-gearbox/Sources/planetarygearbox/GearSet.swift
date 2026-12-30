import Parts

// What the gears share, and the rest of the gearbox follows.
struct GearSet {

    let ratio: Int
    let module, width, play: Double
    let gap = 0.5  // between the gears and the carrier

    // Three planets fit evenly when the sun's and the ring's teeth add up to a multiple of 3
    let ringTeeth: Int = 72
    var sunTeeth: Int { ringTeeth / (ratio - 1) }

    var ring: Gear { Gear(teeth: ringTeeth, module: module, play: play, inside: true) }
    var sun: Gear { Gear(teeth: sunTeeth, module: module, play: play) }
    var planet: Gear { Gear(teeth: (ringTeeth - sunTeeth) / 2, module: module, play: play) }

    let places: [Double] = [0, 120, 240]                     // of the planets, in degrees
    var axis: Double { sun.distance(to: planet) }            // from the middle to a planet's
    var axles: [SIMD2<Double>] { Pattern.circle(3, d: 2 * axis) }

    // The largest bearing that leaves enough of the planet around it. The screw through it is the planet's axle
    var bearing: Bearing.Size {
        let most = planet.root - 2 * 2.2
        return [.b625, .b624].first { $0.dimensions.outer <= most } ?? .b623
    }
    var bearingAt: Double { (width - bearing.dimensions.width) / 2 }  // halfway up the planet
    var axle: Metric { Metric(bearing.dimensions.bore) }

    // A planet's own turn at a place around the sun, so its teeth stand in the ring's gaps there
    func planetAngle(_ place: Double) -> Double { -place * ring.teeth / planet.teeth }
    // and the sun's, so its teeth stand in the planets' gaps
    func sunAngle(_ turn: Double) -> Double { turn + 180.0 * (planet.teeth - 1) / sun.teeth }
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

        gears.sun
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
        let bearing = Bearing(gears.bearing)

        gears.planet
            .subtracting { Circle(d: bearing.outer - 2 * shoulder) }
            .extruded(h: gears.width)
            .subtracting { bearing.seat(depth: gears.width - gears.bearingAt).offset(z: gears.width) }
    }
}
