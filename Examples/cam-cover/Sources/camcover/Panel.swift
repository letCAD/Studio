import LetCADParts

// The chipboard with its cam lock.
struct Panel: Solid {

    let color = "#c8a878"
    let thickness = 16

    let hole: Double
    let depth: Double

    var body: some Solid {
        Box(40, 40, thickness)
            .subtracting { Hole.drilled(d: hole, depth: 12).offset(z: thickness) }
        // the cam, with its slot
        Cylinder(d: hole - 0.5, h: 12 - depth)
            .subtracting { Box(hole * 0.6, 1.2, 2).offset(z: 10.5 - depth) }
            .offset(z: thickness - 12)
    }
}
