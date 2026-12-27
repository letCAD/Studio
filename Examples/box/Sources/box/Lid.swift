import LetCAD

struct Lid: Solid {

    let color = "#e8994a"
    let fit = 0.2
    var height = 3  // 1...20
    var plug = 3    // 1...10

    // the room inside the case
    let width, depth, wall: Double

    var body: some Solid {
        Stack(.down) {
            Box(width + 2 * wall, depth + 2 * wall, height)
            Box(width - 2 * fit, depth - 2 * fit, plug)
        }
        // for a label
        .cut(on: .top, depth: 0.6) { Rectangle(width * 2 / 3, depth / 2) }
    }
}
