import LetCAD

// Snaps over a screw cap, which the lip holds in.
struct Cover: Solid {

    let color = "#9dcfed"
    let wall = 1.8
    let outerRounding = 3
    let innerRounding = 2

    var diameter = 20  // 14...40
    var height = 5.8   // 5...20
    var lip = 0.4      // 0.2...0.8

    var body: some Solid {
        let inside = diameter / 2 - wall

        Cylinder(d: diameter, h: height)
            .rounded(outerRounding, edges: .bottom)
            .subtracting {
                Cylinder(r: inside, h: height)
                    .rounded(innerRounding, edges: .bottom)
                    .offset(z: wall)
            }
            .adding {
                // sloped both ways, to snap on and to print without supports
                Revolved(Outline([[inside, height - 2 * lip], [inside - lip, height - lip], [inside, height]]))
            }
    }
}
