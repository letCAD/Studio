import Shapes

// The open cup the battery stands in, standing on its floor at z = 0.
struct Cup: Solid {
    // code2cad: 1...5 Cup: Floor
    var floor: Double = 2

    var enclosure = Enclosure()  // the sizes it shares with the cap, set by the Model

    var body: some Solid {
        Cylinder(r: enclosure.outerRadius, h: floor + enclosure.splitHeight)
            .subtracting {
                Cylinder(r: enclosure.innerRadius, h: enclosure.splitHeight + 1).offset(z: floor)
            }
            .color("#5b8ec4")  // the viewer's colour picker writes back here
    }
}
