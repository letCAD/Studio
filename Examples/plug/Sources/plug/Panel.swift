import LetCAD

// The chipboard the plug goes in.
struct Panel: Solid {

    let color = "#c9a77c"
    let thickness = 16

    let hole, depth: Double

    var body: some Solid {
        Box(30, 30, thickness)
            .hole(hole, on: .top, depth: .mm(depth))
    }
}
