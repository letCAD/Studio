import LetCADParts
import LetCAD

// 16 mm chipboard with the hole the plug goes in, standing on its back. Shown, never printed.
struct Panel: Solid {
    var hole: Double = 5  // the plug's, set by the Model
    var depth: Double = 12
    let thickness: Double = 16

    var body: some Solid {
        Box(30, 30, thickness)
            .subtracting { Hole.drilled(d: hole, depth: depth).offset(z: thickness) }
    }
}
