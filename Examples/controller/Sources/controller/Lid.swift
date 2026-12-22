import LetCADParts

struct Lid: Solid {

    let color = "#e8994a"

    var thickness = 4  // 2...8

    let width, depth: Double
    let screw: Metric
    let holes: [SIMD2<Double>]

    var body: some Solid {
        Box(width, depth, thickness)
            .rounded(3, edges: .vertical)
            .subtracting {
                Hole.counterbore(screw, depth: thickness, head: .button)
                    .at(holes).offset(z: thickness)
            }
    }
}
