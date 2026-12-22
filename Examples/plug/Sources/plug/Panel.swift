import LetCADParts

// The chipboard the plug goes in.
struct Panel: Solid {

    let color = "#c9a77c"
    let thickness = 16

    let hole: Double
    let depth: Double

    var body: some Solid {
        Box(30, 30, thickness)
            .subtracting { Hole.drilled(d: hole, depth: depth).offset(z: thickness) }
    }
}
