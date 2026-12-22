import LetCADParts

// The chipboard the plug goes in. Shown, never printed.
struct Panel: Solid {

    let thickness = 16
    var hole = 5  // the plug's, set by the Model
    var depth = 12

    var body: some Solid {
        Box(30, 30, thickness)
            .subtracting { Hole.drilled(d: hole, depth: depth).offset(z: thickness) }
    }
}
