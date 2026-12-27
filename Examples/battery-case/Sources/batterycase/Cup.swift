import LetCAD

struct Cup: Solid {

    let color = "#ffffff"
    let material = Material.pla

    // the room inside
    let radius, height, wall: Double

    var body: some Solid {
        Cylinder(r: radius + wall, h: height + wall)
            .hollow(wall: wall, open: .top)
    }
}
