import LetCAD

struct Case: Solid {

    let color = "#5b8ec4"

    // the room inside
    let width, depth, height, wall: Double

    var body: some Solid {
        Box(width + 2 * wall, depth + 2 * wall, height + wall)
            .fillet(3, edges: .vertical)
            .cut(on: .top, depth: .mm(height)) { Rectangle(width, depth) }
    }
}
