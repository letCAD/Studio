import Shapes

// The open cup the battery stands in. The battery stands on z = 0, so the floor goes below it.
struct Cup {
    // code2cad: 1...5 Cup: Floor
    var floor: Double = 2
    // code2cad: color cup
    var color = "#5b8ec4"

    @SolidBuilder func body(_ e: Enclosure) -> some Solid {
        Cylinder(r: e.outerRadius, h: floor + e.splitHeight)
            .subtracting {
                Cylinder(r: e.innerRadius, h: e.splitHeight + 1).offset(z: floor)
            }
            .offset(z: -floor)
    }
}
