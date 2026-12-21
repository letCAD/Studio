import LetCADParts
import LetCAD

// 16 mm chipboard with the cam lock in its hole, standing on its back. Shown, never printed.
struct Panel: Solid {
    var hole: Double = 15  // the cover's, set by the Model
    var depth: Double = 3
    let thickness: Double = 16

    var body: some Solid {
        Box(40, 40, thickness)
            .subtracting { Hole.drilled(d: hole, depth: 12).offset(z: thickness) }
        // the cam, sunk `depth` below the face
        Cylinder(d: hole - 0.5, h: 12 - depth).offset(z: thickness - 12)
            .subtracting { Box(hole * 0.6, 1.2, 2).offset(z: thickness - depth - 1.5) }  // its slot
    }
}
