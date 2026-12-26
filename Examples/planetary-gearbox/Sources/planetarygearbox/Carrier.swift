import Parts

// The two halves that hold the planets. They clamp the bearings' inner rings between them, with a screw through each.

// Three arms from the middle to the planets.
struct Arms {

    let gears: GearSet
    let hub: Double

    var head: SocketHeadScrew.Head { ButtonHeadScrew.head(gears.axle) ?? SocketHeadScrew.head(gears.axle) }
    var width: Double { head.diameter + 5 }
    var post: Double { gears.gap + gears.bearingAt }  // from an arm to the bearing

    var outline: some Profile {
        Circle(d: hub)
            .adding { for place in gears.places { Slot(gears.axis + width, width).at(x: gears.axis / 2).rotated(place) } }
            .fillet(4)
    }

    // narrower than the inner ring, so they don't rub on the outer one
    var posts: some Solid { Cylinder(d: gears.axle.diameter + 2, h: post).at(gears.axles) }
}

// The upper half, with the output shaft. The screws bite into it.
struct Carrier: Solid {

    let color = "#5aa469"
    let thickness = 6
    let shaft = 12
    let sticksOut = 16

    let gears: GearSet

    var body: some Solid {
        let arms = Arms(gears: gears, hub: 24)
        let up = 1 + 10 + sticksOut  // past the room and the lid

        arms.outline.extruded(h: thickness)
            .adding {
                arms.posts.offset(z: -arms.post)
                Cylinder(d: shaft + 3, h: 1).offset(z: thickness)  // stands against the bearing in the lid
                Cylinder(d: shaft, h: up)
                    .subtracting { Box(shaft, shaft, sticksOut).offset(x: 0.9 * shaft, z: up - sticksOut + 2) }
                    .offset(z: thickness)
            }
            .subtracting { Hole.tap(gears.axle, depth: thickness + arms.post + 1).at(gears.axles).offset(z: thickness) }
    }
}

// The lower half, with a hole the sun's shaft turns in.
struct CarrierPlate: Solid {

    let color = "#7dbb88"
    let floor = 2.5  // under the screw heads

    let gears: GearSet

    var arms: Arms { Arms(gears: gears, hub: 22) }
    var head: Double { arms.head.height }
    var thickness: Double { head + floor }

    var body: some Solid {
        arms.outline.extruded(h: thickness)
            .adding { arms.posts.offset(z: thickness) }
            .subtracting {
                Cylinder(d: 12, h: thickness + 2).offset(z: -1)
                Hole.counterbore(gears.axle, depth: thickness + arms.post + 1, head: .button, fit: .close)
                    .rotated(180, around: .x)
                    .at(gears.axles)
            }
    }
}
