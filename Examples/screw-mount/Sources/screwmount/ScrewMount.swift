import LetCAD

// Holds a screw level above a surface. The nut and the washer slide in from below.
struct ScrewMount: Solid {

    let depth = 20
    let housing = 17
    let rounding = 0.8
    let washer = 11

    var width = 50        // 48...90
    var thickness = 4     // 2...8
    var screw = 5.2       // 3...6
    var screwLength = 12  // 11...16
    var nut = 8.2         // 5.5...9
    var nutHeight = 4     // 2...5

    var axis: Double { housing / 2 }  // the screw's height
    var opening: Plane { Plane(at: [0, depth / 2, axis], facing: .front) }

    var body: some Solid {
        plate
            .adding { dome }
            .subtracting {
                screwHole
                nutSlot
            }
            .color("#9dcfed")
    }

    var plate: some Solid {
        Box(width, depth, thickness)
            .fillet(2, edges: .vertical)
            .fillet(rounding, edges: .top)
            .cut(on: .top) {
                Slot(10, 5).at(x: 10 - width / 2)
                Slot(10, 5).at(x: width / 2 - 10)
            }
    }

    var dome: some Solid {
        arch(housing)
            .extruded(h: depth - axis)
            .placed(on: opening)
            .fillet(rounding, edges: .back.excluding(.bottom))
            .adding {
                Cylinder(d: housing, h: axis).offset(y: axis - depth / 2)
                Sphere(d: housing).offset(y: axis - depth / 2, z: axis)
            }
    }

    // drawn along the screw, from the opening in
    var screwHole: some Solid {
        Group {
            Cylinder(d: screw, h: screwLength)
            Cone(d1: screw, d2: 0, h: 0.3 * screw).offset(z: screwLength)  // the drill's tip
            arch(washer).extruded(h: 3).offset(z: 3)
        }
        .placed(on: opening)
    }

    var nutSlot: some Solid {
        Box(nut, nutHeight, axis + nut / 2 + 0.4)
            .offset(y: depth / 2 - 6 - nutHeight / 2)
    }

    // round above the screw, straight down to the ground
    func arch(_ width: Double) -> some Profile {
        Circle(d: width)
            .adding { Rectangle(width, axis).at(y: -axis / 2) }
    }
}
