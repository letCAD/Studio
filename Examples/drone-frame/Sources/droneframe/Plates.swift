import Parts

// Cut from carbon sheet. The clamp and the main plate hold the arms between them.
struct Clamp: Solid {

    let color = "#2f343b"
    let material = Material.carbon
    let thickness = 2

    let layout: Layout

    var body: some Solid {
        Rectangle(41, 41).chamfer(4)
            .subtracting { Slot(14, 6) }
            .extruded(h: thickness)
            .subtracting { Hole.clearance(Layout.screw, depth: thickness + 1).at(layout.stack + layout.inner).offset(z: thickness) }
    }
}

struct MainPlate: Solid {

    let color = "#2f343b"
    let material = Material.carbon
    let thickness = 2

    let layout: Layout

    var body: some Solid {
        layout.plate
            .subtracting { Slot(14, 6) }
            .extruded(h: thickness)
            .subtracting { Hole.clearance(Layout.screw, depth: thickness + 1).at(layout.stack + layout.inner + layout.posts).offset(z: thickness) }
    }
}

// The battery lies on it, with a strap through the long slots.
struct TopPlate: Solid {

    let color = "#2f343b"
    let material = Material.carbon
    let thickness = 2

    let layout: Layout

    var body: some Solid {
        layout.plate
            .subtracting {
                Slot(22, 3).rotated(90).at(x: -15)
                Slot(22, 3).rotated(90).at(x: 15)
                Rectangle(16, 2 * layout.half - 32).fillet(4)
            }
            .extruded(h: thickness)
            .subtracting { Hole.clearance(Layout.screw, depth: thickness + 1).at(layout.posts).offset(z: thickness) }
    }
}

extension Material {
    static let carbon = Material.custom("Carbon fibre sheet", stiffness: 50000, strength: 500, poisson: 0.1)
}
