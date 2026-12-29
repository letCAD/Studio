import LetCAD

// The chipboard with its cam lock.
struct Panel: Solid {

    let color = "#c8a878"
    let thickness = 16

    let hole, depth: Double

    var body: some Solid {
        Box(40, 40, thickness)
            .hole(hole, on: .top, depth: 12)
        // the cam, with its slot
        Cylinder(d: hole - 0.5, h: 12 - depth)
            .cut(on: .top, depth: 1.5) { Rectangle(hole * 0.6, 1.2) }
            .offset(z: thickness - 12)
    }
}
