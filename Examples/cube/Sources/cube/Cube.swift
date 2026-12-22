import LetCAD

// A cube with rounded edges, standing on z = 0. The smallest LetCAD model: start from this one.
struct Cube: Solid {
    // size: 5...100 Side
    var side: Double = 34.3
    // size: 0...15 Edge rounding
    var rounding: Double = 7.35
    var color: Color = "#5b8ec4"

    var body: some Solid {
        Box(side)
        .rounded(rounding)  // a rounding too big for the cube is made smaller, with a note
    }
}
