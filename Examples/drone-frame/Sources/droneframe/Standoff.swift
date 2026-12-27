import Parts

struct Standoff: Solid {

    let color = "#e8a33d"
    let material = Material.aluminium6061

    let height: Double

    var body: some Solid {
        Cylinder(d: 5, h: height)
            .chamfer(0.4)
            .subtracting { Hole.tap(Layout.screw, depth: height + 1).offset(z: height) }
    }
}
