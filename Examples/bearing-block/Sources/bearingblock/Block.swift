import LetCAD
import Parts

// The bearing presses in from the front, against a shoulder at the back.
struct Block: Solid {

    let color = "#000000"
    let material = Material.nylonPA12
    let shoulder = 3
    let thickness = 8

    var wall = 5      // 3...10
    var fit = 0.3     // 0...0.3

    let bearing: Bearing.Size
    let screw: Metric
    let axis: Double  // the shaft's height

    var housing: Double { bearing.dimensions.outer + 2 * wall }
    var depth: Double { bearing.dimensions.width + shoulder }
    var ear: Double { 2 * Washer.sizes(screw).outer }
    var screwSpacing: Double { housing + ear }
    var front: Plane { Plane(at: [0, -depth / 2, axis], facing: .front) }

    var body: some Solid {
        Arch(housing, h: axis)
            .adding { Rectangle(housing + 2 * ear, thickness).at(y: thickness / 2) }
            .extruded(h: depth, both: true)
            .placed(on: Plane(facing: .front))
            .chamfer(0.6, edges: [.front, .back])
            .subtracting {
                Bearing(bearing).seat(fit: fit, through: shoulder + 1).placed(on: front)
                Hole.clearance(screw, depth: thickness + 1)
                    .at(Pattern.row(2, spacing: screwSpacing))
                    .offset(z: thickness)
            }
    }
}
