import LetCAD

struct Lid: Solid {

    let color = "#e8994a"

    let width: Double
    let depth: Double
    let wall: Double
    var height = 3  // 1...20
    var gap = 0.2   // 0...1 Gap around the lid
    var label = 1   // toggle: Recess for a label
    var plug = 3    // 1...10 Plug depth

    var body: some Solid {
        Stack(.down) {
            Box(width + 2 * wall, depth + 2 * wall, height)
            Box(width - 2 * gap, depth - 2 * gap, plug)  // slides into the case
        }
        .subtracting {
            if label > 0.5 {
                Box(width * 2 / 3, depth / 2, 1.6).offset(z: height - 0.6)
            }
        }
    }
}
