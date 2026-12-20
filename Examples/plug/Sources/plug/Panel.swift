import Shapes

// 16 mm chipboard with the hole the plug goes in, standing on its back. Shown, never printed.
struct Panel: Solid {
    var hole: Double = 5  // the plug's, set by the Model
    var depth: Double = 12
    let thickness: Double = 16

    var body: some Solid {
        Box(30, 30, thickness)
            .subtracting { Cylinder(d: hole, h: depth + 1).offset(z: thickness - depth) }
    }
}
