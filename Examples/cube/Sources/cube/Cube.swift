import Shapes

// A cube with rounded edges, standing on z = 0. The smallest Shapes model: start from this one.
struct Cube: Solid {
    // code2cad: 5...100 Cube: Side
    var side: Double = 34.3
    // code2cad: 0...15 Cube: Edge rounding
    var rounding: Double = 7.35
    // code2cad: color
    var color = "#5b8ec4"

    var body: some Solid {
        Box(side)
        .rounded(rounding)  // a rounding too big for the cube is made smaller, with a note
    }
}
