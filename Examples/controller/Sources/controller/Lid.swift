import LetCADParts

struct Lid: Solid {

    let color = "#e8994a"

    // 2...8
    var thickness = 4

    var housing = Housing()  // set by the Model

    var body: some Solid {
        Box(housing.outerWidth, housing.outerDepth, thickness)
            .rounded(3, edges: .vertical)
            .subtracting {
                Hole.counterbore(housing.screws.thread, depth: thickness, head: .button)
                    .at(housing.posts).offset(z: thickness)
            }
    }
}
