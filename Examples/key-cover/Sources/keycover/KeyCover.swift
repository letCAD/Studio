import LetCAD

// Holds the head of a key, which slides in under the lid, and hangs on a ring.
struct KeyCover: Solid {

    let color = "#9dcfed"
    let wall = 1
    let ringHole = 6
    let ringOffset = 6  // from the outer edge
    let lidEdge = 2     // from the middle
    let slope = 0.6     // under the lid's edge

    var diameter = 26.3  // 24...36
    var height = 4.3     // 3.5...8
    var slot = 10        // 6...16

    var body: some Solid {
        let pocket = diameter - 2 * wall
        let underLid = height - wall

        Cylinder(d: diameter, h: height)
            .subtracting {
                Box(2 * diameter, 2 * diameter, wall)
                    .offset(x: lidEdge - diameter, z: underLid)
                Cylinder(d: ringHole, h: height)
                    .offset(x: ringOffset + ringHole / 2 - diameter / 2)
            }
            .rounded(0.4, edges: [.top, .circles])
            .subtracting {
                Cylinder(d: pocket, h: underLid - wall)
                    .offset(z: wall)
                Box(diameter, slot, underLid - wall)
                    .offset(x: diameter / 2, z: wall)
                Cylinder(d: pocket, h: height).intersecting {
                    Box(diameter, 2, slope)
                        .placed(on: Plane(at: [lidEdge + slope, 0, underLid], facing: [-1, 0, -1]))
                }
            }
    }
}
