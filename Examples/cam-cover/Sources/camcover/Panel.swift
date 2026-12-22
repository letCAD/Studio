import LetCADParts

// The chipboard with its cam lock. Its face is z = 0.
struct Panel: Solid {

    let color = "#c8a878"
    let thickness = 16

    let hole: Double
    let depth: Double

    var body: some Solid {
        Box(40, 40, thickness).down(thickness)
            .subtracting { Hole.drilled(d: hole, depth: 12) }
        // the cam, with its slot
        Cylinder(d: hole - 0.5, h: 12 - depth).down(12)
            .subtracting { Box(hole * 0.6, 1.2, 2).down(depth + 1.5) }
    }
}
