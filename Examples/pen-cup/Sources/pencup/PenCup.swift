import LetCAD

// A six-sided cup that turns on its way up: one sketch, rounded, stood up with a twist, and the same sketch made smaller for
// the inside.
struct PenCup: Solid {
    // size: 50...100 Cup: Width
    var width: Double = 72
    // size: 60...130 Cup: Height
    var height: Double = 95
    // size: -180...180 Cup: Twist
    var twist: Double = 60
    // size: 1...15 Cup: Corner rounding
    var corner: Double = 9
    // size: 1.2...4 Cup: Wall
    var wall: Double = 2
    // size: 0...6 Foot: How far it stands out
    var foot: Double = 3
    var color: Color = "#5b8ec4"

    let floor = 3.0

    var body: some Solid {
        // rounded before it is twisted: afterwards its corners are spirals
        let outline = Outline.regular(6, acrossFlats: width).rounded(corner)
        let inside = height - floor + 1  // 1 mm past the rim, for a clean cut

        outline.extruded(h: height, twist: twist)
            .adding { outline.offset(by: foot).extruded(h: floor) }
            .subtracting {
                // turned as far as the outside is at the floor, and on at the same rate
                outline.offset(by: -wall)
                    .extruded(h: inside, twist: twist * inside / height)
                    .rotated(twist * floor / height)
                    .offset(z: floor)
            }
            .cut(on: .bottom, depth: 0.6) { Text("PENS", size: 12) }
    }
}
