import LetCAD

struct PenCup: Solid {

    let color = "#5b8ec4"
    let corner = 9
    let wall = 2
    let foot = 3
    let floor = 3

    // 50...100
    var width = 72
    // 60...130
    var height = 95
    // -180...180
    var twist = 60

    var body: some Solid {
        let outline = Outline.regular(6, acrossFlats: width).rounded(corner)
        let inside = height - floor + 1  // 1 mm past the rim, for a clean cut

        outline.extruded(h: height, twist: twist)
            .adding { outline.offset(by: foot).extruded(h: floor) }
            .subtracting {
                // starts turned as far as the outside is at the floor
                outline.offset(by: -wall)
                    .extruded(h: inside, twist: twist * inside / height)
                    .rotated(twist * floor / height)
                    .offset(z: floor)
            }
            .cut(on: .bottom, depth: 0.6) { Text("PENS", size: 12) }
    }
}
