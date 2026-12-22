import LetCADParts

// The chipboard with its cam lock. Shown, never printed.
struct Panel: Solid {

    let thickness = 16
    var hole = 15  // the cover's, set by the Model
    var depth = 3

    var body: some Solid {
        Box(40, 40, thickness)
            .subtracting { Hole.drilled(d: hole, depth: 12).offset(z: thickness) }
        // the cam, with its slot
        Cylinder(d: hole - 0.5, h: 12 - depth).offset(z: thickness - 12)
            .subtracting { Box(hole * 0.6, 1.2, 2).offset(z: thickness - depth - 1.5) }
    }
}
