import Parts

struct Lid: Solid {

    let color = "#e8994a"

    var thickness = 4  // 2...8

    let width, depth: Double
    let screw: Metric
    let holes: [SIMD2<Double>]

    var body: some Solid {
        Box(width, depth, thickness)
            .fillet(3, edges: .vertical)
            .hole(screw, on: .top, at: holes, head: .button)
    }
}
