import Parts

// Bought, and only drawn to see how it all fits. The motor is a common 2207, for 5 inch propellers.
struct Motor: Solid {

    static let screws = Pattern.circle(4, d: 16)
    static let seat = 21  // where the propeller stands

    let color = "#8d99a6"

    var body: some Solid {
        Cylinder(d: 27, h: 5).chamfer(1)
        Cylinder(d: 22, h: 8).offset(z: 4)
        Cylinder(d: 27.5, h: 10).chamfer(1.5, edges: .top).offset(z: 8.5)
        Cylinder(d: 10, h: 3).offset(z: 18)
        Cylinder(d: 5, h: 14).offset(z: 20)
    }
}

struct Propeller: Solid {

    let color = "#5b8ec4"

    let diameter: Double

    var body: some Solid {
        Cylinder(d: 13, h: 6)
            .adding {
                Outline(from: [0, -3], .curve([diameter / 6, -13], [diameter / 2 - 6, -9], to: [diameter / 2, -1]), .line(to: [diameter / 2, 3]),
                        .curve([diameter / 3, 6], [diameter / 6, 5], to: [0, 3]))
                    .extruded(h: 1.2)
                    .rotated(14, around: .x)
                    .offset(z: 3)
                    .repeated(3)
            }
            .subtracting { Cylinder(d: 5, h: 10).offset(z: -1) }
    }
}

// The speed controller below and the flight controller above, on the stack screws.
struct FlightStack: Solid {

    let color = "#3f7d58"

    var body: some Solid {
        for z in [0, 7] {
            Box(36, 36, 1.6)
                .fillet(3, edges: .vertical)
                .adding { Box(16, 14, 2.5).offset(z: 1) }
                .subtracting { Hole.clearance(Layout.screw, depth: 3).at(Pattern.corners(30.5, 30.5)).offset(z: 2) }
                .offset(z: z)
        }
    }
}
