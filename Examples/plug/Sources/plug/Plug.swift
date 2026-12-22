import LetCAD

// Covers a screw hole in flat-pack furniture. The head stands on z = 0, the stem goes down.
struct Plug: Solid {

    let color = "#e8e4dc"
    let headHeight = 2
    let dome = 0.7
    let tip = 1  // a chamfer that finds the hole

    var hole = 5           // 3...12
    var depth = 12         // 4...20
    var headDiameter = 12  // 6...25
    var length = 8         // 3...15
    var grip = 0.25        // 0...0.6

    var stem: Double { hole - 0.2 }  // slides in, the ribs do the gripping

    var body: some Solid {
        Stack(.down) {
            Cylinder(d: headDiameter, h: headHeight)
                .rounded(headHeight * dome, edges: .top)
            shank
        }
    }

    private var shank: some Solid {
        Stack(.up) {
            Cone(d1: stem - tip, d2: stem, h: tip)
            Cylinder(d: stem, h: length - tip)
        }
        .adding {
            // each box crosses the stem, so it makes two ribs
            Box(hole + 2 * grip, 0.6, length - tip)
                .offset(z: tip)
                .repeated(2, over: 180)
                .rotated(45)
        }
        .subtracting { Box(1, hole + 2, length * 0.6).offset(z: -0.01) }  // the split, so it squeezes in
    }
}
