import LetCAD

struct Cup: Solid {

    let color = "#5b8ec4"
    let floor = 2

    var enclosure = Enclosure()  // set by the Model

    var body: some Solid {
        Cylinder(r: enclosure.outerRadius, h: floor + enclosure.splitHeight)
            .subtracting {
                Cylinder(r: enclosure.innerRadius, h: enclosure.splitHeight + 1).offset(z: floor)
            }
    }
}
