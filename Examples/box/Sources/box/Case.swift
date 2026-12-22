import LetCAD

struct Case: Solid {

    let color = "#5b8ec4"

    let width: Double
    let depth: Double
    let height: Double
    let wall: Double
    var corner = 3  // 0...10 Corner rounding

    var body: some Solid {
        Box(width + 2 * wall, depth + 2 * wall, height + wall)
            .rounded(corner, edges: .vertical)
            .subtracting { Box(width, depth, height + 1).offset(z: wall) }
    }
}
