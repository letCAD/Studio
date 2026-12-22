import LetCAD

struct Cup: Solid {

    let color = "#5b8ec4"

    // the room inside
    let radius, height, wall: Double

    var body: some Solid {
        Cylinder(r: radius + wall, h: height + wall)
            .hollow(wall: wall, open: .top)
    }
}
