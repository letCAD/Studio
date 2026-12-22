import LetCAD

struct Cup: Solid {

    let color = "#5b8ec4"

    // the room inside
    let radius: Double
    let height: Double
    let wall: Double

    var body: some Solid {
        Cylinder(r: radius + wall, h: height + wall)
            .down(wall)
            .subtracting { Cylinder(r: radius, h: height + 1) }
    }
}
