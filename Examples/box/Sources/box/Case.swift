import LetCAD

struct Case: Solid {

    let color = "#5b8ec4"

    // the room inside
    let width, depth, height, wall: Double

    var body: some Solid {
        Box(width + 2 * wall, depth + 2 * wall, height + wall)
            .rounded(3, edges: .vertical)
            .subtracting { Box(width, depth, height + 1).offset(z: wall) }
    }
}
