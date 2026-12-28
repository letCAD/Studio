import Parts

// Points along X, from the middle of the drone to the motor. Its inner end is a right angle, so four of them fit together.
struct Arm: Solid {

    static let inner = 10.0                    // the first screw
    static let outer = 30.5 / 2.0.squareRoot() // the second, under a corner of the electronics

    let color = "#d9603b"
    let material = Material.carbon
    let fit = 0.2  // between two arms
    let pad = 30   // under the motor

    let reach, width, thickness: Double

    var body: some Solid {
        let half = width / 2

        Outline([[fit, 0], [fit + half, -half], [reach, -half], [reach, half], [fit + half, half]])
            .adding { Circle(d: pad).at(x: reach) }
            .fillet(3)
            .subtracting {
                Circle(d: 7).at(x: reach)  // the end of the motor's shaft
            }
            .extruded(h: thickness)
            .subtracting {
                Hole.clearance(Layout.screw, depth: thickness + 1).at([[Self.inner, 0], [Self.outer, 0]] + Motor.screws.map { $0 + [reach, 0] })
                    .offset(z: thickness)
            }
    }
}
