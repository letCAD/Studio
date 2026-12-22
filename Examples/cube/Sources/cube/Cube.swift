import LetCAD

// A cube with rounded edges, standing on z = 0. The smallest LetCAD model: start from this one.
struct Cube: Solid {
    // 5...100
    var side: Double = 34.3
    // 0...15
    var edgeRounding: Double = 7.35
    var color: Color = "#5b8ec4"

    var body: some Solid {
        Box(side)
        .rounded(edgeRounding)  // a rounding too big for the cube is made smaller, with a note
    }
}
