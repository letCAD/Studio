import LetCAD

// Holds a screw level above a surface. The nut and the washer slide in from below.
struct ScrewMount: Solid {

    let depth = 20
    let corner = 2
    let rounding = 0.8
    let housing = 17
    let washer = 11
    let washerRoom = 3
    let washerDepth = 3  // from the opening
    let nutDepth = 6
    let slot = 5
    let slotLength = 10
    let slotOffset = 10  // from the plate's end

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
                for x in [slotOffset - width / 2, width / 2 - slotOffset] {
                    Slot(slotLength, slot).at(x: x).extruded(h: thickness)
                }
            }
            .color("#9dcfed")
    }

    var plate: some Solid {
        Rectangle(width, depth).fillet(corner)
            .extruded(h: thickness)
            .fillet(rounding, edges: .top)
    }

    var dome: some Solid {
        let end = axis - depth / 2

        return Group {
            arch(housing).extruded(h: depth - axis)
                .placed(on: opening)
                .fillet(rounding, edges: .back.excluding(.bottom))
            Cylinder(d: housing, h: axis).offset(y: end)
            Sphere(d: housing).offset(y: end, z: axis)
        }
    }

    // drawn along the screw, from the opening in
    var screwHole: some Solid {
        Group {
            Cylinder(d: screw, h: screwLength)
            Cone(d1: screw, d2: 0, h: 0.3 * screw).offset(z: screwLength)  // the drill's tip
            arch(washer).extruded(h: washerRoom).offset(z: washerDepth)
        }
        .placed(on: opening)
    }

    var nutSlot: some Solid {
        Box(nut, nutHeight, axis + nut / 2 + 0.4)
            .offset(y: (depth - nutHeight) / 2 - nutDepth)
    }

    // round above the screw, straight down to the ground
    func arch(_ width: Double) -> some Profile {
        Circle(d: width)
            .adding { Rectangle(width, axis).at(y: -axis / 2) }
    }
}
